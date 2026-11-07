import AppKit
import Combine
import SwiftUI

/// All signed-in Claude accounts, in the order they were added.
@MainActor
final class UsageStore: ObservableObject {
    static let shared = UsageStore()

    @Published private(set) var accounts: [AccountSession] = []
    /// The account the Claude Code CLI is signed in with (see `ClaudeCodeWatcher`).
    @Published private(set) var claudeCodeEmail: String?
    private(set) var isAsleep = false
    private var subscriptions: [String: AnyCancellable] = [:]

    private static let accountsKey = "accounts"
    /// The mascot shows at most this many critters.
    static let maxVisible = CritterFormation.maxCritters

    /// Accounts shown in the widget and menu bar.
    var visibleAccounts: [AccountSession] { accounts.filter(\.enabled) }
    /// The account the menu bar shows.
    var primary: AccountSession? { visibleAccounts.first }
    var hasAccounts: Bool { !accounts.isEmpty }

    func setClaudeCodeEmail(_ email: String?) {
        if email != claudeCodeEmail { claudeCodeEmail = email }
    }

    /// True when this account is the one Claude Code is using.
    func isClaudeCodeAccount(_ account: AccountSession?) -> Bool {
        guard let account, let email = claudeCodeEmail else { return false }
        return account.label.caseInsensitiveCompare(email) == .orderedSame
    }

    func account(id: String?) -> AccountSession? {
        accounts.first { $0.id == id }
    }

    private init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.accountsKey),
           let records = try? JSONDecoder().decode([AccountSession.Record].self, from: data) {
            records.forEach { register(AccountSession(record: $0)) }
        } else {
            migrateSingleAccount()
        }
    }

    /// Versions before multi-account kept one session under a fixed Keychain item.
    private func migrateSingleAccount() {
        let defaults = UserDefaults.standard
        guard let cookie = Keychain.load(item: Keychain.legacyItem) else { return }
        let browserAccount = defaults.string(forKey: "signedInBrowserAccount")
        let snapshot = defaults.data(forKey: "lastSnapshot").flatMap { try? JSONDecoder().decode(UsageSnapshot.self, from: $0) }
        let record = AccountSession.Record(
            id: UUID().uuidString, label: browserAccount ?? "", enabled: true,
            browserAccount: browserAccount, snapshot: snapshot
        )
        Keychain.save(cookie, item: Keychain.item(for: record.id))
        register(AccountSession(record: record, cookieHeader: cookie))
        persist()
        Keychain.delete(item: Keychain.legacyItem)
        defaults.removeObject(forKey: "signedInBrowserAccount")
        defaults.removeObject(forKey: "lastSnapshot")
    }

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isAsleep = true
                self?.accounts.forEach { $0.stop() }
            }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isAsleep = false
                self?.refreshAll()
            }
        }
        refreshAll()
    }

    // MARK: - Accounts

    /// Adds a login, or updates the matching account if it's already in the list
    /// (e.g. signing in again after its login ended).
    func add(cookieHeader: String, browserAccount: String? = nil) {
        Task {
            let found = await ClaudeAPI(cookieHeader: cookieHeader).fetchAccountLabel()
            let label = found ?? browserAccount
            if let label, let existing = accounts.first(where: { $0.label.caseInsensitiveCompare(label) == .orderedSame }) {
                if visibleAccounts.count < Self.maxVisible { existing.enabled = true }
                existing.setSession(cookieHeader: cookieHeader, label: label, browserAccount: browserAccount)
            } else {
                let record = AccountSession.Record(
                    id: UUID().uuidString, label: label ?? "", enabled: visibleAccounts.count < Self.maxVisible,
                    browserAccount: browserAccount, snapshot: nil
                )
                let account = AccountSession(record: record, cookieHeader: cookieHeader)
                register(account)
                account.setSession(cookieHeader: cookieHeader, label: label, browserAccount: browserAccount)
            }
            persist()
            DesktopWidgetController.shared.syncWithPreferences()
        }
    }

    /// Signs one account out of Claude Usage.
    func remove(_ account: AccountSession) {
        account.forget()
        subscriptions[account.id] = nil
        accounts.removeAll { $0.id == account.id }
        // Never leave every remaining account hidden.
        if visibleAccounts.isEmpty, let first = accounts.first {
            setEnabled(first, true)
        }
        persist()
        DesktopWidgetController.shared.syncWithPreferences()
    }

    /// Shows or hides an account in the widget and menu bar, without signing it out.
    /// At least one account always stays visible.
    func setEnabled(_ account: AccountSession, _ enabled: Bool) {
        guard enabled ? canShow(account) : canHide(account) else { return }
        account.enabled = enabled
        if enabled { account.refreshIfStale() } else { account.stop() }
        persist()
    }

    func canShow(_ account: AccountSession) -> Bool {
        account.enabled || visibleAccounts.count < Self.maxVisible
    }

    func canHide(_ account: AccountSession) -> Bool {
        !account.enabled || visibleAccounts.count > 1
    }

    private func register(_ account: AccountSession) {
        account.onChange = { [weak self] in self?.persist() }
        // Re-render anything watching the store when an account changes.
        subscriptions[account.id] = account.objectWillChange.sink { [weak self] _ in
            MainActor.assumeIsolated { self?.objectWillChange.send() }
        }
        accounts.append(account)
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(accounts.map(\.record)) else { return }
        UserDefaults.standard.set(data, forKey: Self.accountsKey)
    }

    // MARK: - Refreshing

    func refreshAll() {
        visibleAccounts.forEach { $0.refresh() }
    }

    func refreshIfStale(maxAge: TimeInterval = 60) {
        visibleAccounts.forEach { $0.refreshIfStale(maxAge: maxAge) }
    }

    func rescheduleAll() {
        accounts.forEach { $0.scheduleNextRefresh() }
    }
}
