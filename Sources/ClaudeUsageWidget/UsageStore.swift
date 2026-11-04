import AppKit
import SwiftUI

@MainActor
final class UsageStore: ObservableObject {
    static let shared = UsageStore()

    enum Status: Equatable {
        case signedOut(reason: String?)
        case ok
        case error(String)
    }

    @Published private(set) var snapshot: UsageSnapshot?
    @Published private(set) var status: Status
    @Published private(set) var isRefreshing = false

    private var cookieHeader: String?
    private var organization: (id: String, plan: String, fetchedAt: Date)?
    private var timer: Timer?
    private var isAsleep = false
    private static let cacheKey = "lastSnapshot"

    var isSignedIn: Bool { cookieHeader != nil }

    private init() {
        cookieHeader = Keychain.load()
        status = cookieHeader == nil ? .signedOut(reason: nil) : .ok
        if cookieHeader != nil,
           let data = UserDefaults.standard.data(forKey: Self.cacheKey),
           let cached = try? JSONDecoder().decode(UsageSnapshot.self, from: data) {
            snapshot = cached
        }
    }

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isAsleep = true
                self?.timer?.invalidate()
            }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isAsleep = false
                self?.refresh()
            }
        }
        refresh()
    }

    // MARK: - Session

    func signIn(cookieHeader: String) {
        Keychain.save(cookieHeader)
        self.cookieHeader = cookieHeader
        organization = nil
        status = .ok
        refresh()
        DesktopWidgetController.shared.syncWithPreferences()
    }

    func signOut(reason: String? = nil) {
        Keychain.delete()
        UserDefaults.standard.removeObject(forKey: Self.cacheKey)
        cookieHeader = nil
        organization = nil
        snapshot = nil
        timer?.invalidate()
        status = .signedOut(reason: reason)
        DesktopWidgetController.shared.syncWithPreferences()
    }

    // MARK: - Refreshing

    func refreshIfStale(maxAge: TimeInterval = 60) {
        if let fetched = snapshot?.fetchedAt, Date.now.timeIntervalSince(fetched) < maxAge { return }
        refresh()
    }

    func refresh() {
        guard let cookie = cookieHeader, !isRefreshing else { return }
        isRefreshing = true
        Task {
            defer {
                isRefreshing = false
                scheduleNextRefresh()
            }
            do {
                let next = try await load(cookie: cookie)
                guard cookieHeader == cookie else { return } // signed out mid-flight
                withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) { snapshot = next }
                status = .ok
                if let data = try? JSONEncoder().encode(next) {
                    UserDefaults.standard.set(data, forKey: Self.cacheKey)
                }
            } catch ClaudeAPIError.sessionExpired {
                signOut(reason: ClaudeAPIError.sessionExpired.errorDescription)
            } catch {
                status = .error(error.localizedDescription)
            }
        }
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
        guard isSignedIn, !isAsleep else { return }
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
