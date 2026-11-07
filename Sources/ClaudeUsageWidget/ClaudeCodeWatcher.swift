import Foundation

/// Follows which Claude account the Claude Code CLI is signed in with, by watching its
/// config file (`~/.claude.json`, key `oauthAccount.emailAddress`). Uses a file-system
/// event source, so it costs nothing while the file doesn't change.
@MainActor
final class ClaudeCodeWatcher {
    static let shared = ClaudeCodeWatcher()

    private var source: DispatchSourceFileSystemObject?
    private var pendingRead: Task<Void, Never>?
    private var retryTimer: Timer?

    /// Honors `CLAUDE_CONFIG_DIR` when the app was started with it; otherwise the default.
    private var configURL: URL {
        if let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: dir).appendingPathComponent(".claude.json")
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
    }

    func start() {
        read()
        watch()
    }

    /// Reads the signed-in email. Missing file, API-key login or logged out → nil.
    private func read() {
        let url = configURL
        Task.detached(priority: .utility) {
            var email: String?
            if let data = try? Data(contentsOf: url),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let account = json["oauthAccount"] as? [String: Any],
               let value = account["emailAddress"] as? String, !value.isEmpty {
                email = value
            }
            await MainActor.run { UsageStore.shared.setClaudeCodeEmail(email) }
        }
    }

    private func watch() {
        source?.cancel()
        source = nil
        let descriptor = open(configURL.path, O_EVTONLY)
        guard descriptor >= 0 else {
            // Not there yet (Claude Code not installed or never signed in): look again later.
            scheduleRetry()
            return
        }
        retryTimer?.invalidate()
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .extend, .delete, .rename, .revoke],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let source = self.source else { return }
                // Claude Code saves by replacing the file, so follow the new one.
                let replaced = !source.data.isDisjoint(with: [.delete, .rename, .revoke])
                self.fileChanged(replaced: replaced)
            }
        }
        source.setCancelHandler { close(descriptor) }
        self.source = source
        source.resume()
    }

    /// Claude Code writes this file often; read it at most once a second.
    private func fileChanged(replaced: Bool) {
        if replaced {
            source?.cancel()
            source = nil
        }
        pendingRead?.cancel()
        pendingRead = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, !Task.isCancelled else { return }
            self.read()
            if self.source == nil { self.watch() }
        }
    }

    private func scheduleRetry() {
        retryTimer?.invalidate()
        let timer = Timer(timeInterval: 120, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.start() }
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        retryTimer = timer
    }
}
