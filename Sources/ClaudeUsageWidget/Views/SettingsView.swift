import ServiceManagement
import SwiftUI

/// Contents of the Settings window (see `SettingsWindowController`).
struct SettingsView: View {
    @EnvironmentObject private var store: UsageStore

    @AppStorage(Prefs.refreshMinutes) private var refreshMinutes = 5
    @AppStorage(Prefs.showPercentInMenuBar) private var showPercent = true
    @AppStorage(Prefs.desktopWidgetEnabled) private var widgetEnabled = true
    @AppStorage(Prefs.widgetFloatsOnTop) private var widgetOnTop = true
    @AppStorage(Prefs.animateMascot) private var animateMascot = true
    @AppStorage(Prefs.mascotScale) private var mascotScale = 1.0
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            section("Account") {
                if store.isSignedIn {
                    HStack(spacing: 10) {
                        ClaudeMark(size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Signed in to Claude")
                                .font(.system(size: 13, weight: .semibold))
                            Text(store.snapshot.map { "\($0.planName) plan" } ?? "Loading plan…")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Sign Out", role: .destructive) { store.signOut() }
                    }
                } else {
                    SignInOptions()
                }
            }

            section("Refresh every") {
                Picker("", selection: $refreshMinutes) {
                    ForEach(Prefs.refreshChoices, id: \.self) { Text("\($0) min").tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: refreshMinutes) { store.scheduleNextRefresh() }
            }

            section("Display") {
                Toggle("Show session % in menu bar", isOn: $showPercent)
                Toggle("Desktop mascot", isOn: $widgetEnabled)
                    .onChange(of: widgetEnabled) { DesktopWidgetController.shared.syncWithPreferences() }
                HStack(spacing: 8) {
                    Text("Mascot size")
                    Image(systemName: "textformat.size.smaller")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Slider(value: $mascotScale, in: Prefs.mascotScaleRange, step: 0.1)
                    Image(systemName: "textformat.size.larger")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                    Text("\(Int((mascotScale * 100).rounded()))%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                }
                .disabled(!widgetEnabled)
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

            HStack {
                Text("Claude Usage \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Quit Claude Usage") { NSApp.terminate(nil) }
            }
        }
        .toggleStyle(.switch)
        .padding(22)
        .frame(width: 380)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .font(.system(size: 13))
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
        }
    }
}
