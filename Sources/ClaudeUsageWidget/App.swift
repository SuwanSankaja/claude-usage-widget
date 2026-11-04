import AppKit
import ServiceManagement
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
        // Shown in the top-left "Claude Usage" menu while the Settings window is open.
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { SettingsWindowController.shared.show() }
                    .keyboardShortcut(",")
                Button("Sign Out") { store.signOut() }
                    .disabled(!store.isSignedIn)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.registerDefaults()
        NSApp.setActivationPolicy(.accessory)
        enableLaunchAtLoginOnce()
        MainActor.assumeIsolated {
            UsageStore.shared.start()
            DesktopWidgetController.shared.syncWithPreferences()
            BrowserSignIn.shared.resumeAfterRelaunchIfNeeded()
        }
    }

    /// Start at login by default, but only for the installed copy and only once,
    /// so turning it off in Settings sticks.
    private func enableLaunchAtLoginOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Prefs.didSetUpLoginItem),
              Bundle.main.bundlePath.hasPrefix("/Applications/")
        else { return }
        try? SMAppService.mainApp.register()
        defaults.set(true, forKey: Prefs.didSetUpLoginItem)
    }
}

enum Prefs {
    static let refreshMinutes = "refreshMinutes"
    static let showPercentInMenuBar = "showPercentInMenuBar"
    static let showRemaining = "showRemaining"
    static let desktopWidgetEnabled = "desktopWidgetEnabled"
    static let widgetFloatsOnTop = "widgetFloatsOnTop"
    static let animateMascot = "animateMascot"
    static let mascotScale = "mascotScale"
    static let mascotScaleRange: ClosedRange<Double> = 0.6...2.0
    static let didSetUpLoginItem = "didSetUpLoginItem"

    static let refreshChoices = [1, 2, 5, 15, 30]

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            refreshMinutes: 5,
            showPercentInMenuBar: true,
            showRemaining: false,
            desktopWidgetEnabled: true,
            widgetFloatsOnTop: true,
            animateMascot: true,
            mascotScale: 1.0,
        ])
    }
}
