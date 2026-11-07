import SwiftUI

/// Always-visible mascot: one critter per shown account, holding hands, each with
/// its session % and plan. Click a critter to open that account's card.
struct MascotWidgetView: View {
    @EnvironmentObject private var store: UsageStore
    @ObservedObject var state: WidgetState
    @AppStorage(Prefs.animateMascot) private var animate = true
    @AppStorage(Prefs.widgetFloatsOnTop) private var floatsOnTop = true
    @AppStorage(Prefs.desktopWidgetEnabled) private var enabled = true
    @AppStorage(Prefs.mascotScale) private var mascotScale = 1.0

    static let cardWidth: CGFloat = 280
    static let outerPadding: CGFloat = 12
    static var expandedWidth: CGFloat { cardWidth + outerPadding * 2 }

    private var visible: [AccountSession] { store.visibleAccounts }

    /// The account whose card is open, falling back to the first one.
    private var selected: AccountSession? {
        visible.first { $0.id == state.selectedID } ?? visible.first
    }

    var body: some View {
        VStack(spacing: 8) {
            critters
                .offset(x: state.mascotShift)

            // Stays in the layout while it fades, so the window only resizes when it's invisible.
            if state.expanded {
                ExpandedCard(account: selected, showsLabel: visible.count > 1)
                    .opacity(state.cardVisible ? 1 : 0)
                    .scaleEffect(state.cardVisible ? 1 : 0.94, anchor: .top)
                    .offset(y: state.cardVisible ? 0 : -6)
                    .allowsHitTesting(state.cardVisible)
            }
        }
        .padding(Self.outerPadding)
        .fixedSize()
        .contextMenu {
            Button("Refresh now") { store.refreshAll() }
            Button(state.cardVisible ? "Hide usage" : "Show usage") {
                DesktopWidgetController.shared.toggleFromClick(accountID: selected?.id)
            }
            Divider()
            Toggle("Keep above other windows", isOn: $floatsOnTop)
            Toggle("Animate", isOn: $animate)
            Divider()
            Button("Settings…") { SettingsWindowController.shared.show() }
            Button("Hide mascot") { enabled = false }
            Button("Quit Claude Usage") { NSApp.terminate(nil) }
        }
        .onChange(of: floatsOnTop) { DesktopWidgetController.shared.syncWithPreferences() }
        .onChange(of: enabled) { DesktopWidgetController.shared.syncWithPreferences() }
    }

    /// Neighbouring critters overlap by one pixel-grid unit, so their hands join.
    @ViewBuilder
    private var critters: some View {
        if visible.isEmpty {
            critter(nil, index: 0, count: 1)
        } else {
            HStack(alignment: .top, spacing: -MascotLayerView.u * mascotScale) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, account in
                    critter(account, index: index, count: visible.count)
                }
            }
        }
    }

    private func critter(_ account: AccountSession?, index: Int, count: Int) -> some View {
        let isOpen = state.cardVisible && account != nil && account?.id == selected?.id
        return MascotColumn(
            account: account,
            holdsLeft: index > 0,
            holdsRight: index < count - 1,
            isOpen: isOpen && count > 1,
            paused: !animate || state.animationPaused,
            scale: mascotScale,
            grows: isOpen || (account == nil && state.cardVisible)
        )
        .onTapGesture { DesktopWidgetController.shared.toggleFromClick(accountID: account?.id) }
        .help(help(for: account, isOpen: isOpen))
    }

    private func help(for account: AccountSession?, isOpen: Bool) -> String {
        guard let account else { return state.cardVisible ? "Click to close" : "Click to sign in" }
        let name = visible.count > 1 ? "\(account.displayLabel)\n" : ""
        return name + (isOpen ? "Click to close" : "Click to show usage")
    }
}

/// One critter with its usage pill and plan underneath.
private struct MascotColumn: View {
    @EnvironmentObject private var store: UsageStore
    let account: AccountSession?
    let holdsLeft: Bool
    let holdsRight: Bool
    let isOpen: Bool
    let paused: Bool
    let scale: CGFloat
    let grows: Bool

    var body: some View {
        let width = MascotRenderer.pointSize.width * scale
        VStack(spacing: 4 * scale) {
            PixelMascot(
                mood: MascotMood(account: account),
                lookingAround: account?.isRefreshing ?? false,
                paused: paused,
                holdsLeft: holdsLeft,
                holdsRight: holdsRight
            )
            .frame(width: width, height: MascotRenderer.pointSize.height * scale)
            .scaleEffect(grows ? 1.06 : 1, anchor: .bottom)

            UsagePill(account: account, isOpen: isOpen, scale: scale)
                .fixedSize()
            planCaption
                .fixedSize()
        }
        // Lay out at the critter's width so neighbours' hands meet; pills may overhang.
        .frame(width: width)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var planCaption: some View {
        if let account {
            Text(account.isSignedIn ? (account.snapshot?.planName ?? " ") : "Signed out")
                .font(.system(size: 9.5 * scale, weight: .semibold, design: .rounded))
                .foregroundStyle(account.isSignedIn ? Theme.claude : Color.secondary)
                .padding(.top, -2 * scale)
        }
    }
}

private struct UsagePill: View {
    let account: AccountSession?
    let isOpen: Bool
    var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: 5 * scale) {
            if let session = account?.snapshot?.session {
                Circle()
                    .fill(Theme.barColors(for: session.utilization)[1])
                    .frame(width: 6 * scale, height: 6 * scale)
                Text(UsageFormat.percentLabel(session.utilization, remaining: false))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: session.utilization))
            } else {
                Text(account?.isSignedIn == true ? "…" : "Sign in")
            }
        }
        .font(.system(size: 11 * scale, weight: .semibold, design: .rounded))
        .padding(.horizontal, 8 * scale)
        .padding(.vertical, 3 * scale)
        .widgetBackground(cornerRadius: 10 * scale)
        .overlay(
            RoundedRectangle(cornerRadius: 10 * scale, style: .continuous)
                .strokeBorder(Theme.claude, lineWidth: 1.5 * scale)
                .opacity(isOpen ? 1 : 0)
        )
    }
}

private struct ExpandedCard: View {
    let account: AccountSession?
    let showsLabel: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let account {
                AccountCardBody(account: account, showsLabel: showsLabel)
            } else {
                Text("Your usage")
                    .font(.system(size: 13, weight: .semibold))
                VStack(alignment: .leading, spacing: 10) {
                    Text("Sign in to see your session and weekly limits.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    SignInOptions()
                }
            }
        }
        .padding(16)
        .frame(width: MascotWidgetView.cardWidth)
        .widgetBackground()
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }
}

private struct AccountCardBody: View {
    @ObservedObject var account: AccountSession
    let showsLabel: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Text("Your usage")
                    .font(.system(size: 13, weight: .semibold))
                if let plan = account.snapshot?.planName {
                    PlanBadge(plan: plan)
                }
                Spacer()
                if account.isSignedIn {
                    RefreshButton(account: account, size: 22)
                }
            }
            if showsLabel {
                Text(account.displayLabel)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }

        AccountUsageContent(account: account, compact: true)

        if account.isSignedIn {
            UpdatedLabel(account: account, size: 10.5)
                .foregroundStyle(.tertiary)
        }
    }
}
