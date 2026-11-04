import AppKit

/// "Sign in with <default browser>": finds the claude.ai logins in the user's own
/// browser profiles and lets them pick one, or log in to another account there.
@MainActor
final class BrowserSignIn: ObservableObject {
    static let shared = BrowserSignIn()

    /// A claude.ai login found in one of the browser's profiles.
    struct Account: Identifiable, Equatable {
        var id: String { cookieHeader }
        let cookieHeader: String
        /// Email when claude.ai shares it, otherwise the organization name.
        let label: String
        let plan: String
        let profileName: String
    }

    enum Phase: Equatable {
        case idle
        case scanning(browser: String)
        case choosing(browser: String, accounts: [Account])
        /// Waiting for a login (other than `known`) to appear in the browser.
        case waiting(browser: String, switching: Bool)
        case needsPermission(browser: String)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    private var task: Task<Void, Never>?
    private var context: (browser: Browser, reader: BrowserSessionReader, key: Data?)?
    /// Logins already offered (or rejected), so "use a different account" waits for a new one.
    private var known: Set<String> = []

    var defaultBrowser: Browser? { Browser.systemDefault() }

    func start() {
        guard let browser = defaultBrowser, browser.canImportSession else {
            LoginWindowController.shared.show()
            return
        }
        task?.cancel()
        phase = .scanning(browser: browser.name)
        task = Task { await scan(browser) }
    }

    func choose(_ account: Account) {
        finish(account)
    }

    /// Opens claude.ai in the browser so the user can switch to (or log in with)
    /// another account there, then picks up the new login.
    func useDifferentAccount() {
        guard let context else { return start() }
        task?.cancel()
        let switching = !known.isEmpty
        phase = .waiting(browser: context.browser.name, switching: switching)
        task = Task { await waitForNewLogin(context.browser, context.reader, key: context.key) }
    }

    func cancel() {
        task?.cancel()
        task = nil
        phase = .idle
    }

    // MARK: - Flow

    private func scan(_ browser: Browser) async {
        let reader = BrowserSessionReader(browser: browser)
        known = []
        do {
            // Check access to the browser's data first (macOS may ask), so we don't
            // ask for the Keychain key when the cookies can't be read anyway.
            _ = try await Task.detached { try reader.cookieFiles() }.value
            // Asks macOS for the browser's cookie key once (Keychain prompt).
            let key = try await Task.detached { try reader.encryptionKey() }.value
            context = (browser, reader, key)

            let accounts = try await validAccounts(reader, key: key)
            if accounts.isEmpty {
                phase = .waiting(browser: browser.name, switching: false)
                await waitForNewLogin(browser, reader, key: key)
            } else {
                phase = .choosing(browser: browser.name, accounts: accounts)
            }
        } catch {
            handle(error, browser: browser)
        }
    }

    private func waitForNewLogin(_ browser: Browser, _ reader: BrowserSessionReader, key: Data?) async {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        _ = try? await NSWorkspace.shared.open(
            [URL(string: "https://claude.ai/login")!],
            withApplicationAt: browser.appURL,
            configuration: configuration
        )
        do {
            // Browsers write new cookies to disk lazily, so keep checking for a while.
            let deadline = Date.now.addingTimeInterval(5 * 60)
            while Date.now < deadline {
                try await Task.sleep(for: .seconds(2))
                if let account = try await validAccounts(reader, key: key).first {
                    return finish(account)
                }
            }
            phase = .failed("Didn't see a new Claude login in \(browser.name). Sign in there, then try again.")
        } catch {
            handle(error, browser: browser)
        }
    }

    private func handle(_ error: Error, browser: Browser) {
        switch error {
        case is CancellationError: break
        case BrowserSessionError.dataAccessDenied: phase = .needsPermission(browser: browser.name)
        default: phase = .failed(error.localizedDescription)
        }
    }

    /// Logins in the browser that claude.ai still accepts and that we haven't seen yet.
    private func validAccounts(_ reader: BrowserSessionReader, key: Data?) async throws -> [Account] {
        let sessions = try await Task.detached { try reader.sessions(key: key) }.value
        var accounts: [Account] = []
        for session in sessions where !known.contains(session.cookieHeader) {
            known.insert(session.cookieHeader)
            let api = ClaudeAPI(cookieHeader: session.cookieHeader)
            guard let orgs = try? await api.fetchOrganizations() else { continue } // expired or offline
            let org = api.pickOrganization(from: orgs)
            let label = await Self.label(api, org: org)
            // The same person can be signed in from two profiles; list them once.
            guard !accounts.contains(where: { $0.label == label }) else { continue }
            accounts.append(Account(
                cookieHeader: session.cookieHeader,
                label: label,
                plan: org.map(UsageParser.planName(for:)) ?? "",
                profileName: session.profileName
            ))
        }
        return accounts
    }

    private static func label(_ api: ClaudeAPI, org: [String: Any]?) async -> String {
        await api.fetchAccountLabel() ?? org?["name"] as? String ?? "Claude account"
    }

    private func finish(_ account: Account) {
        task = nil
        phase = .idle
        UsageStore.shared.signIn(cookieHeader: account.cookieHeader, browserAccount: account.label)
    }

    // MARK: - Reconnecting

    /// A browser login shares its session with the browser, so logging out there ends
    /// it for the app too. Looks for a new, valid login to the *same* account in the
    /// browser (e.g. after logging out and back in). Never shows any UI.
    func freshSession(for account: String) async -> String? {
        guard let browser = defaultBrowser, browser.canImportSession else { return nil }
        let reader = BrowserSessionReader(browser: browser)
        let key: Data?
        if let context, context.browser.appURL == browser.appURL {
            key = context.key
        } else {
            guard let silentKey = try? await Task.detached(operation: { try reader.encryptionKey(allowUI: false) }).value
            else { return nil }
            key = silentKey
        }
        guard let sessions = try? await Task.detached(operation: { try reader.sessions(key: key) }).value else { return nil }
        for session in sessions {
            let api = ClaudeAPI(cookieHeader: session.cookieHeader)
            guard let orgs = try? await api.fetchOrganizations() else { continue }
            if await Self.label(api, org: api.pickOrganization(from: orgs)) == account {
                return session.cookieHeader
            }
        }
        return nil
    }

    // MARK: - Permissions

    private static let resumeKey = "resumeBrowserSignInAfterRelaunch"

    /// macOS only applies a new Full Disk Access grant to freshly launched apps,
    /// so relaunch and pick the browser sign-in up again.
    func relaunchAndRetry() {
        UserDefaults.standard.set(true, forKey: Self.resumeKey)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    /// Continues a sign-in that was interrupted by `relaunchAndRetry()`.
    func resumeAfterRelaunchIfNeeded() {
        guard UserDefaults.standard.bool(forKey: Self.resumeKey) else { return }
        UserDefaults.standard.removeObject(forKey: Self.resumeKey)
        if !UsageStore.shared.isSignedIn { start() }
    }

    /// Opens Full Disk Access and reveals this app in Finder, so it can be dragged into the list.
    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }
}
