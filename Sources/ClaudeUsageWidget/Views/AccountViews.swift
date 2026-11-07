import SwiftUI

/// One account's usage: pace warning, bars and errors, or a prompt to sign in again.
/// Shared by the menu bar popover and the mascot card.
struct AccountUsageContent: View {
    @ObservedObject var account: AccountSession
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 14 : 16) {
            if !account.isSignedIn {
                VStack(alignment: .leading, spacing: 10) {
                    if case .signedOut(let reason?) = account.status {
                        Text(reason)
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    SignInOptions()
                }
            } else if let snapshot = account.snapshot {
                if let warning = UsageFormat.paceWarning(for: snapshot) {
                    PaceBanner(text: warning)
                }
                UsageRows(snapshot: snapshot, compact: compact)
            } else {
                SkeletonRows()
            }

            if case .error(let message) = account.status {
                ErrorBanner(text: message)
            }
        }
    }
}

/// "Updated just now", "Updated 3 min ago"…
struct UpdatedLabel: View {
    @ObservedObject var account: AccountSession
    var size: CGFloat = 11

    var body: some View {
        TimelineView(.everyMinute) { _ in
            Text(text)
                .font(.system(size: size))
                .foregroundStyle(.secondary)
        }
    }

    private var text: String {
        if account.isRefreshing { return "Updating…" }
        guard let fetched = account.snapshot?.fetchedAt else { return "Not updated yet" }
        if Date.now.timeIntervalSince(fetched) < 60 { return "Updated just now" }
        return "Updated \(fetched.formatted(.relative(presentation: .named)))"
    }
}

/// Small tabs to switch between accounts, each with its session %.
struct AccountTabs: View {
    @EnvironmentObject private var store: UsageStore
    let accounts: [AccountSession]
    let selectedID: String?
    let select: (String) -> Void

    var body: some View {
        if accounts.count > 3 {
            ScrollView(.horizontal, showsIndicators: false) { tabs(stretch: false) }
        } else {
            tabs(stretch: true)
        }
    }

    private func tabs(stretch: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(accounts) { account in
                let selected = account.id == selectedID
                Button { select(account.id) } label: {
                    HStack(spacing: 5) {
                        if store.isClaudeCodeAccount(account) {
                            Image(systemName: "terminal.fill")
                                .foregroundStyle(selected ? .white : Theme.claudeCode)
                        }
                        Text(account.shortLabel)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if let session = account.snapshot?.session {
                            Text(UsageFormat.percentLabel(session.utilization, remaining: false))
                                .monospacedDigit()
                                .foregroundStyle(selected ? .white.opacity(0.85) : .secondary)
                        }
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(selected ? .white : .primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .frame(maxWidth: stretch ? .infinity : nil)
                    .background(Capsule().fill(selected ? Theme.claude : Color.primary.opacity(0.07)))
                    .overlay(Capsule().strokeBorder(Theme.claudeCode, lineWidth: 1.5).opacity(store.isClaudeCodeAccount(account) ? 1 : 0))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(account.displayLabel)
            }
        }
    }
}

/// Marks the account the Claude Code CLI is signed in with.
struct ClaudeCodeBadge: View {
    var body: some View {
        Label("Claude Code", systemImage: "terminal.fill")
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(Theme.claudeCode)
            .background(Capsule().fill(Theme.claudeCode.opacity(0.16)))
            .help("Claude Code on this Mac is signed in with this account")
    }
}
