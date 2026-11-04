import AppKit
import WebKit

/// Shows claude.ai's own login page in a throwaway web view and captures the
/// session cookie once the user is signed in. The web view is released right after.
@MainActor
final class LoginWindowController: NSObject, NSWindowDelegate, WKHTTPCookieStoreObserver {
    static let shared = LoginWindowController()

    private var window: NSWindow?
    private var webView: WKWebView?
    private var dataStore: WKWebsiteDataStore?

    func show() {
        if let window {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }

        let store = WKWebsiteDataStore.nonPersistent()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 460, height: 720), configuration: config)
        webView.customUserAgent = ClaudeAPI.userAgent
        store.httpCookieStore.add(self)

        let window = NSWindow(
            contentRect: webView.frame,
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Sign in to Claude"
        window.contentView = webView
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        self.window = window
        self.webView = webView
        self.dataStore = store

        webView.load(URLRequest(url: URL(string: "https://claude.ai/login")!))
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    nonisolated func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        Task { @MainActor in self.captureSession(from: cookieStore) }
    }

    private func captureSession(from cookieStore: WKHTTPCookieStore) {
        cookieStore.getAllCookies { [weak self] cookies in
            guard let self, self.window != nil else { return }
            let claude = cookies.filter { $0.domain.hasSuffix("claude.ai") }
            guard let session = claude.first(where: { $0.name == "sessionKey" && !$0.value.isEmpty }) else { return }
            var header = "sessionKey=\(session.value)"
            if let org = claude.first(where: { $0.name == "lastActiveOrg" }) {
                header += "; lastActiveOrg=\(org.value)"
            }
            UsageStore.shared.signIn(cookieHeader: header)
            self.window?.close()
        }
    }

    func windowWillClose(_ notification: Notification) {
        dataStore?.httpCookieStore.remove(self)
        webView?.stopLoading()
        window = nil
        webView = nil
        dataStore = nil
    }
}
