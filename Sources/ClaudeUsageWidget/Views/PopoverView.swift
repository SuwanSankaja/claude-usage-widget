import SwiftUI

struct PopoverView: View {
    @EnvironmentObject private var store: UsageStore
    @State private var selectedID: String?

    var body: some View {
        Group {
            if let account = current {
                main(account)
            } else {
                SignInView()
            }
        }
        .frame(width: 340)
        .onAppear { store.refreshIfStale() }
    }

    private var current: AccountSession? {
        store.visibleAccounts.first { $0.id == selectedID } ?? store.primary
    }

    private func main(_ account: AccountSession) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                ClaudeMark()
                Text("Your usage")
                    .font(.system(size: 15, weight: .semibold))
                if let plan = account.snapshot?.planName {
                    PlanBadge(plan: plan)
                }
                Spacer()
                RefreshButton(account: account)
            }

            if store.visibleAccounts.count > 1 {
                AccountTabs(accounts: store.visibleAccounts, selectedID: account.id) { selectedID = $0 }
            } else if account.hasRealLabel {
                HStack(spacing: 6) {
                    Text(account.displayLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    if store.isClaudeCodeAccount(account) { ClaudeCodeBadge() }
                }
                .padding(.top, -10)
            }
            if store.visibleAccounts.count > 1, store.isClaudeCodeAccount(account) {
                ClaudeCodeBadge().padding(.top, -6)
            }

            AccountUsageContent(account: account)

            Divider()
            footer(account)
        }
        .padding(18)
    }

    private func footer(_ account: AccountSession) -> some View {
        HStack(spacing: 6) {
            UpdatedLabel(account: account)
            Spacer()
            DesktopWidgetToggle()
            IconButton(systemName: "gearshape", size: 24, help: "Settings") {
                SettingsWindowController.shared.show()
            }
            IconButton(systemName: "power", size: 24, help: "Quit") {
                NSApp.terminate(nil)
            }
        }
    }
}

struct DesktopWidgetToggle: View {
    @AppStorage(Prefs.desktopWidgetEnabled) private var enabled = true

    var body: some View {
        IconButton(
            systemName: enabled ? "rectangle.on.rectangle.fill" : "rectangle.on.rectangle",
            size: 24,
            help: enabled ? "Hide desktop mascot" : "Show desktop mascot",
            tint: enabled ? Theme.claude : .primary
        ) {
            enabled.toggle()
            DesktopWidgetController.shared.syncWithPreferences()
        }
    }
}
