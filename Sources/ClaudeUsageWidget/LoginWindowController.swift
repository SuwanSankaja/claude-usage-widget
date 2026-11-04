import AppKit
import WebKit

/// Shows claude.ai's own login page in the app's own browser window and captures the
/// session cookie once the user is signed in. This gives the app its own login,
/// independent of the user's browser: logging out there doesn't affect it.
/// The window's storage persists (so Google remembers accounts for next time),
/// but the claude.ai login itself is cleared when the user signs out in the app.
@MainActor
final class LoginWindowController: NSObject, NSWindowDelegate, WKHTTPCookieStoreObserver, WKUIDelegate {
    static let shared = LoginWindowController()

    private var window: NSWindow?
    private var webView: WKWebView?
    private var dataStore: WKWebsiteDataStore?

    /// The app's own, persistent website storage, separate from Safari and other browsers.
    private static let storeID = UUID(uuidString: "6E0B7A52-3C1D-4F7E-9A2B-1C5D8E9F0A31")!
    private static var persistentStore: WKWebsiteDataStore { WKWebsiteDataStore(forIdentifier: storeID) }

    /// Clears claude.ai's cookies and storage from the sign-in window (keeping the
    /// Google/Apple sign-ins), so the next sign-in starts at claude.ai's login page.
    func forgetClaudeLogin() {
        let store = Self.persistentStore
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            let claude = records.filter { $0.displayName.contains("claude.ai") }
            store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: claude) {}
        }
    }
    /// "Continue with Google/Apple" sign in through a popup that must stay linked
    /// to the login page (window.opener), so it gets a real child window here.
    private var popups: [(window: NSWindow, webView: WKWebView)] = []

    func show() {
        if let window {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }

        let store = Self.persistentStore
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 460, height: 720), configuration: config)
        webView.customUserAgent = ClaudeAPI.userAgent
        webView.uiDelegate = self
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

    // MARK: - Popups

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // Must use the configuration WebKit hands us so the popup shares the
        // session and keeps its opener link back to claude.ai.
        let width = windowFeatures.width.map { CGFloat(truncating: $0) } ?? 500
        let height = windowFeatures.height.map { CGFloat(truncating: $0) } ?? 640
        let popupView = WKWebView(frame: NSRect(x: 0, y: 0, width: width, height: height), configuration: configuration)
        popupView.customUserAgent = ClaudeAPI.userAgent
        popupView.uiDelegate = self

        let popup = NSWindow(
            contentRect: popupView.frame,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        popup.title = "Sign in"
        popup.contentView = popupView
        popup.isReleasedWhenClosed = false
        popup.delegate = self
        if let parent = window {
            parent.addChildWindow(popup, ordered: .above)
            let frame = parent.frame
            popup.setFrameTopLeftPoint(NSPoint(x: frame.midX - width / 2, y: frame.maxY - 40))
        } else {
            popup.center()
        }
        popup.makeKeyAndOrderFront(nil)
        popups.append((popup, popupView))
        return popupView
    }

    /// The provider calls window.close() once it has handed the result back.
    func webViewDidClose(_ webView: WKWebView) {
        popups.first { $0.webView === webView }?.window.close()
    }

    // MARK: - Session capture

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
        guard let closing = notification.object as? NSWindow else { return }

        if let index = popups.firstIndex(where: { $0.window === closing }) {
            let popup = popups.remove(at: index)
            popup.webView.stopLoading()
            popup.webView.uiDelegate = nil
            window?.removeChildWindow(closing)
            return
        }

        guard closing === window else { return }
        for popup in popups { popup.window.close() }
        popups.removeAll()
        dataStore?.httpCookieStore.remove(self)
        webView?.stopLoading()
        webView?.uiDelegate = nil
        window = nil
        webView = nil
        dataStore = nil
    }
}
