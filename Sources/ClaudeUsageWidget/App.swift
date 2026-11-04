import AppKit
import SwiftUI

@main
struct ClaudeUsageWidgetApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = UsageStore.shared
    @AppStorage(Prefs.showPercentInMenuBar) private var showPercent = true

    var body: some Scene {
        MenuBarExtra {
            PopoverView()
                .environmentObject(store)
        } label: {
            MenuBarLabel(snapshot: store.snapshot, showPercent: showPercent)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.registerDefaults()
        NSApp.setActivationPolicy(.accessory)
        MainActor.assumeIsolated {
            UsageStore.shared.start()
            DesktopWidgetController.shared.syncWithPreferences()
        }
    }
}

enum Prefs {
    static let refreshMinutes = "refreshMinutes"
    static let showPercentInMenuBar = "showPercentInMenuBar"
    static let showRemaining = "showRemaining"
    static let desktopWidgetEnabled = "desktopWidgetEnabled"
    static let widgetFloatsOnTop = "widgetFloatsOnTop"

    static let refreshChoices = [1, 2, 5, 15, 30]

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            refreshMinutes: 5,
            showPercentInMenuBar: true,
            showRemaining: false,
            desktopWidgetEnabled: false,
            widgetFloatsOnTop: false,
        ])
    }
}
