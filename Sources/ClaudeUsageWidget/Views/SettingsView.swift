import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: UsageStore
    let done: () -> Void

    @AppStorage(Prefs.refreshMinutes) private var refreshMinutes = 5
    @AppStorage(Prefs.showPercentInMenuBar) private var showPercent = true
    @AppStorage(Prefs.desktopWidgetEnabled) private var widgetEnabled = true
    @AppStorage(Prefs.widgetFloatsOnTop) private var widgetOnTop = true
    @AppStorage(Prefs.animateMascot) private var animateMascot = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                IconButton(systemName: "chevron.left", size: 24, help: "Back", action: done)
                Text("Settings")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }

            section("Refresh every") {
                Picker("", selection: $refreshMinutes) {
                    ForEach(Prefs.refreshChoices, id: \.self) { Text("\($0)m").tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: refreshMinutes) { store.scheduleNextRefresh() }
            }

            section("Display") {
                Toggle("Show session % in menu bar", isOn: $showPercent)
                Toggle("Desktop mascot", isOn: $widgetEnabled)
                    .onChange(of: widgetEnabled) { DesktopWidgetController.shared.syncWithPreferences() }
                Toggle("Keep mascot above other windows", isOn: $widgetOnTop)
                    .disabled(!widgetEnabled)
                    .onChange(of: widgetOnTop) { DesktopWidgetController.shared.syncWithPreferences() }
                Toggle("Animate mascot", isOn: $animateMascot)
                    .disabled(!widgetEnabled)
            }

            section("System") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            }

            Divider()

            HStack {
                if let plan = store.snapshot?.planName {
                    Text("Signed in · \(plan) plan")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Sign out", role: .destructive) { store.signOut() }
                    .controlSize(.small)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(18)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            content()
                .font(.system(size: 12.5))
        }
    }
}
