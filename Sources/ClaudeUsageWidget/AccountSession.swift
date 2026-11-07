import SwiftUI

/// One signed-in Claude account: its session, usage and refresh timer.
@MainActor
final class AccountSession: ObservableObject, Identifiable {
    enum Status: Equatable {
        case signedOut(reason: String?)
        case ok
        case error(String)
    }

    /// What's saved between launches (the session cookie itself lives in the Keychain).
    struct Record: Codable {
        var id: String
        var label: String
        var enabled: Bool
        var browserAccount: String?
        var snapshot: UsageSnapshot?
    }

    let id: String
    /// The account's email (or name), shown in Settings and on its card.
    @Published private(set) var label: String
    /// Shown in the widget and menu bar. Hidden accounts stay signed in but aren't polled.
    @Published var enabled: Bool
    @Published private(set) var snapshot: UsageSnapshot?
    @Published private(set) var status: Status
    @Published private(set) var isRefreshing = false

    /// Set when the login was taken from the user's browser: the account's label there,
    /// used to reconnect after the user logs out and back in to the browser.
    private(set) var browserAccount: String?
    private var cookieHeader: String?
    private var organization: (id: String, plan: String, fetchedAt: Date)?
    private var timer: Timer?

    /// Called whenever something worth saving changes.
    var onChange: (() -> Void)?

    static let fallbackLabel = "Claude account"

    var isSignedIn: Bool { cookieHeader != nil }
    var hasRealLabel: Bool { !label.isEmpty && label != Self.fallbackLabel }
    var displayLabel: String { label.isEmpty ? Self.fallbackLabel : label }
    /// "suwan" for "suwan@example.com".
    var shortLabel: String { String(displayLabel.split(separator: "@").first ?? Substring(displayLabel)) }
    var keychainItem: String { Keychain.item(for: id) }

    var record: Record {
        Record(id: id, label: label, enabled: enabled, browserAccount: browserAccount, snapshot: snapshot)
    }

    init(record: Record, cookieHeader: String? = nil) {
        id = record.id
        label = record.label
        enabled = record.enabled
        browserAccount = record.browserAccount
        self.cookieHeader = cookieHeader ?? Keychain.load(item: Keychain.item(for: record.id))
        if self.cookieHeader != nil {
            snapshot = record.snapshot
            status = .ok
        } else {
            status = .signedOut(reason: Self.signedOutReason(browserAccount: record.browserAccount))
        }
    }

    /// Stores a (new) login for this account and refreshes right away.
    func setSession(cookieHeader: String, label: String?, browserAccount: String?) {
        Keychain.save(cookieHeader, item: keychainItem)
        self.cookieHeader = cookieHeader
        if let label, !label.isEmpty { self.label = label }
        self.browserAccount = browserAccount
        organization = nil
        status = .ok
        onChange?()
        refresh()
    }

    /// Removes this account's saved login.
    func forget() {
        timer?.invalidate()
        Keychain.delete(item: keychainItem)
        cookieHeader = nil
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - Refreshing

    func refreshIfStale(maxAge: TimeInterval = 60) {
        if let fetched = snapshot?.fetchedAt, Date.now.timeIntervalSince(fetched) < maxAge { return }
        refresh()
    }

    func refresh() {
        guard enabled, let cookie = cookieHeader, !isRefreshing else { return }
        isRefreshing = true
        Task {
            defer {
                isRefreshing = false
                scheduleNextRefresh()
            }
            do {
                var active = cookie
                let next: UsageSnapshot
                do {
                    next = try await load(cookie: cookie)
                } catch ClaudeAPIError.sessionExpired {
                    // A browser login ends when the user logs out in the browser.
                    // If they're signed back in to the same account there, carry on.
                    guard let account = browserAccount,
                          let fresh = await BrowserSignIn.shared.freshSession(for: account),
                          fresh != cookie, cookieHeader == cookie
                    else { throw ClaudeAPIError.sessionExpired }
                    Keychain.save(fresh, item: keychainItem)
                    cookieHeader = fresh
                    organization = nil
                    active = fresh
                    next = try await load(cookie: fresh)
                }
                guard cookieHeader == active else { return } // signed out mid-flight
                if !hasRealLabel, let found = await ClaudeAPI(cookieHeader: active).fetchAccountLabel() {
                    label = found
                }
                withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) { snapshot = next }
                status = .ok
                onChange?()
            } catch ClaudeAPIError.sessionExpired {
                guard cookieHeader == cookie else { return }
                expire()
            } catch {
                status = .error(error.localizedDescription)
            }
        }
    }

    /// The login stopped working: keep the account listed so the user can sign in again.
    private func expire() {
        forget()
        organization = nil
        snapshot = nil
        status = .signedOut(reason: Self.signedOutReason(browserAccount: browserAccount))
        onChange?()
    }

    private static func signedOutReason(browserAccount: String?) -> String {
        browserAccount != nil
            ? "Signed out of Claude in \(Browser.systemDefault()?.name ?? "your browser"). Sign in again to keep tracking this account."
            : "This account's login has ended. Sign in again to keep tracking it."
    }

    private func load(cookie: String) async throws -> UsageSnapshot {
        let api = ClaudeAPI(cookieHeader: cookie)
        // The org (and plan) rarely changes, so only look it up hourly.
        if organization == nil || Date.now.timeIntervalSince(organization!.fetchedAt) > 3600 {
            let orgs = try await api.fetchOrganizations()
            guard let org = api.pickOrganization(from: orgs), let id = org["uuid"] as? String else {
                throw ClaudeAPIError.noChatOrganization
            }
            organization = (id, UsageParser.planName(for: org), .now)
        }
        let org = organization!
        do {
            let usage = try await api.fetchUsage(orgID: org.id)
            return UsageParser.snapshot(usage: usage, planName: org.plan)
        } catch {
            organization = nil
            throw error
        }
    }

    /// One timer at a time, with generous tolerance so macOS can coalesce wake-ups.
    func scheduleNextRefresh() {
        timer?.invalidate()
        guard enabled, isSignedIn, !UsageStore.shared.isAsleep else { return }
        let minutes = UserDefaults.standard.integer(forKey: Prefs.refreshMinutes)
        var interval = TimeInterval(max(1, minutes) * 60)
        // Refresh right after the session resets so the bar drops back to 0.
        if let reset = snapshot?.session?.resetsAt {
            let untilReset = reset.timeIntervalSinceNow + 5
            if untilReset > 5 { interval = min(interval, untilReset) }
        }
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer.tolerance = min(60, interval * 0.2)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
