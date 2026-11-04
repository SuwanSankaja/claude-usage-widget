import AppKit
import SwiftUI

/// A borderless, draggable panel that sits on the desktop like a widget.
@MainActor
final class DesktopWidgetController {
    static let shared = DesktopWidgetController()

    private var panel: WidgetPanel?

    var isVisible: Bool { panel?.isVisible ?? false }

    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: Prefs.desktopWidgetEnabled), UsageStore.shared.isSignedIn {
            show(floating: defaults.bool(forKey: Prefs.widgetFloatsOnTop))
        } else {
            panel?.orderOut(nil)
        }
    }

    private func show(floating: Bool) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.level = floating
            ? .floating
            : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.orderFrontRegardless()
    }

    private func makePanel() -> WidgetPanel {
        let host = NSHostingController(rootView: DesktopWidgetView().environmentObject(UsageStore.shared))
        host.sizingOptions = [.preferredContentSize]

        let panel = WidgetPanel(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: 190),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // drawn by SwiftUI so the transparent margin stays clean
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]

        if !panel.setFrameUsingName("DesktopWidget"), let screen = NSScreen.main {
            let visible = screen.visibleFrame
            panel.setFrameTopLeftPoint(NSPoint(x: visible.maxX - 300, y: visible.maxY - 20))
        }
        panel.setFrameAutosaveName("DesktopWidget")
        return panel
    }
}

final class WidgetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
