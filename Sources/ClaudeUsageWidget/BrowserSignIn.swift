import AppKit

/// "Sign in with <default browser>": opens claude.ai in the user's own browser
/// (with their saved accounts) and picks up the session once they're logged in.
@MainActor
final class BrowserSignIn: ObservableObject {
    static let shared = BrowserSignIn()

    enum Phase: Equatable {
        case idle
        case waiting(browser: String)
        case needsPermission(browser: String)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    private var task: Task<Void, Never>?

    var defaultBrowser: Browser? { Browser.systemDefault() }

    func start() {
        guard let browser = defaultBrowser, browser.canImportSession else {
            LoginWindowController.shared.show()
            return
        }
        task?.cancel()
        phase = .waiting(browser: browser.name)
        task = Task { await run(browser) }
    }

    func cancel() {
        task?.cancel()
        task = nil
        phase = .idle
    }

    private func run(_ browser: Browser) async {
        let reader = BrowserSessionReader(browser: browser)
        var rejected: Set<String> = []
        do {
            // Check access to the browser's data first (macOS may ask), so we don't
            // ask for the Keychain key when the cookies can't be read anyway.
            _ = try await Task.detached { try reader.cookieFiles() }.value
            // Asks macOS for the browser's cookie key once (Keychain prompt).
            let key = try await Task.detached { try reader.encryptionKey() }.value

            if let header = try await validSession(reader, key: key, rejected: &rejected) {
                return finish(header)
            }

            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            _ = try? await NSWorkspace.shared.open(
                [URL(string: "https://claude.ai/login")!],
                withApplicationAt: browser.appURL,
                configuration: configuration
            )

            // Browsers write new cookies to disk lazily, so keep checking for a while.
            let deadline = Date.now.addingTimeInterval(5 * 60)
            while Date.now < deadline {
                try await Task.sleep(for: .seconds(2))
                if let header = try await validSession(reader, key: key, rejected: &rejected) {
                    return finish(header)
                }
            }
            phase = .failed("Didn't find a Claude login in \(browser.name) yet. Sign in there, then try again.")
        } catch is CancellationError {
            phase = .idle
        } catch BrowserSessionError.dataAccessDenied {
            phase = .needsPermission(browser: browser.name)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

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

    /// Returns the browser's session only if claude.ai still accepts it.

    private func validSession(_ reader: BrowserSessionReader, key: Data?, rejected: inout Set<String>) async throws -> String? {
        guard let header = try await Task.detached(operation: { try reader.sessionCookieHeader(key: key) }).value,
              !rejected.contains(header)
        else { return nil }
        do {
            _ = try await ClaudeAPI(cookieHeader: header).fetchOrganizations()
            return header
        } catch ClaudeAPIError.sessionExpired {
            rejected.insert(header)
            return nil
        } catch {
            // Network hiccup: let the normal refresh surface any real problem.
            return header
        }
    }

    private func finish(_ header: String) {
        task = nil
        phase = .idle
        UsageStore.shared.signIn(cookieHeader: header)
    }
}
