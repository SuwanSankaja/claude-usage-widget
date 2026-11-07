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
    @State private var addingAccount = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            section(store.accounts.count > 1 ? "Accounts" : "Account") {
                if store.hasAccounts {
                    ForEach(store.accounts) { account in
                        AccountSettingsRow(account: account, showsToggle: store.accounts.count > 1)
                        Divider()
                    }
                    DisclosureGroup(isExpanded: $addingAccount) {
                        SignInOptions().padding(.top, 6)
                    } label: {
                        Label("Add another account", systemImage: "plus.circle.fill")
                            .foregroundStyle(Theme.claude)
                            .contentShape(Rectangle())
                            .onTapGesture { withAnimation { addingAccount.toggle() } }
                    }
                    if store.accounts.count > 1 {
                        Text("Turned-off accounts stay signed in but are hidden from the mascot and menu bar. Up to \(UsageStore.maxVisible) can be shown at once.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    SignInOptions()
                }
            }
            .onChange(of: store.accounts.count) { addingAccount = false }

            section("Refresh every") {
                Picker("", selection: $refreshMinutes) {
                    ForEach(Prefs.refreshChoices, id: \.self) { Text("\($0) min").tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: refreshMinutes) { store.rescheduleAll() }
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

/// One account in Settings: who it is, its plan, a "show" switch and Sign Out.
private struct AccountSettingsRow: View {
    @EnvironmentObject private var store: UsageStore
    @ObservedObject var account: AccountSession
    let showsToggle: Bool

    var body: some View {
        HStack(spacing: 10) {
            ClaudeMark(size: 30)
                .opacity(account.enabled ? 1 : 0.45)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(account.displayLabel)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if store.isClaudeCodeAccount(account) { ClaudeCodeBadge() }
                }
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(account.isSignedIn ? Color.secondary : Color.orange)
            }
            Spacer(minLength: 6)
            if showsToggle {
                Toggle("Show", isOn: Binding(
                    get: { account.enabled },
                    set: { store.setEnabled(account, $0) }
                ))
                .labelsHidden()
                .controlSize(.small)
                .disabled(account.enabled ? !store.canHide(account) : !store.canShow(account))
                .help(help)
            }
            Button("Sign Out", role: .destructive) { store.remove(account) }
                .controlSize(.small)
        }
    }

    private var help: String {
        if account.enabled && !store.canHide(account) { return "At least one account stays visible" }
        if !account.enabled && !store.canShow(account) { return "The mascot shows up to \(UsageStore.maxVisible) accounts" }
        return "Show this account on the mascot and in the menu bar"
    }

    private var detail: String {
        guard account.isSignedIn else { return "Signed out: sign in again to track it" }
        let plan = account.snapshot.map { "\($0.planName) plan" } ?? "Loading plan…"
        return account.enabled ? plan : "\(plan) · hidden"
    }
}
