import SwiftUI

/// Always-visible mascot: one critter per shown account (up to four), each with its
/// session % and plan. Two stand side by side holding hands; three form a triangle and
/// four a square. Click a critter to open that account's card.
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

    @ViewBuilder
    private var critters: some View {
        if visible.isEmpty {
            critter(nil, spot: CritterFormation.Spot(center: .zero), count: 1, part: .whole)
        } else {
            let shown = Array(visible.prefix(CritterFormation.maxCritters))
            let spots = CritterFormation.spots(count: shown.count)
            let s = mascotScale
            let half = CGSize(width: MascotRenderer.pointSize.width / 2, height: MascotRenderer.pointSize.height / 2)
            // Each column's top edge, with its labels above or below the critter.
            let tops = spots.map { $0.labelsAbove ? $0.center.y + half.height - MascotColumn.height : $0.center.y - half.height }
            let originX = (spots.map(\.center.x).min() ?? 0) - half.width
            let originY = tops.min() ?? 0
            let width = ((spots.map(\.center.x).max() ?? 0) + half.width - originX) * s
            let height = ((tops.max() ?? 0) + MascotColumn.height - originY) * s
            // Every critter (with its arms) first, then every pill on top, so an arm
            // never covers a neighbour's pill.
            ZStack(alignment: .topLeading) {
                ForEach([MascotColumn.Part.figure, .labels], id: \.self) { part in
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, account in
                        let spot = spots[index]
                        critter(account, spot: spot, count: shown.count, part: part)
                            .position(
                                x: (spot.center.x - originX) * s,
                                y: (tops[index] + MascotColumn.height / 2 - originY) * s
                            )
                    }
                }
            }
            .frame(width: width, height: height, alignment: .topLeading)
        }
    }

    private func critter(_ account: AccountSession?, spot: CritterFormation.Spot, count: Int, part: MascotColumn.Part) -> some View {
        let isOpen = state.cardVisible && account != nil && account?.id == selected?.id
        return MascotColumn(
            account: account,
            spot: spot,
            isOpen: isOpen && count > 1,
            paused: !animate || state.animationPaused,
            scale: mascotScale,
            // A lone critter puffs up a little while its card is open; critters holding
            // hands stay put (the open one's pill is outlined instead).
            grows: count == 1 && state.cardVisible,
            isClaudeCode: store.isClaudeCodeAccount(account),
            part: part
        )
        .onTapGesture { DesktopWidgetController.shared.toggleFromClick(accountID: account?.id) }
        .help(help(for: account, isOpen: isOpen))
    }

    private func help(for account: AccountSession?, isOpen: Bool) -> String {
        guard let account else { return state.cardVisible ? "Click to close" : "Click to sign in" }
        var lines: [String] = []
        if visible.count > 1 { lines.append(account.displayLabel) }
        if store.isClaudeCodeAccount(account) { lines.append("Signed in to Claude Code") }
        lines.append(isOpen ? "Click to close" : "Click to show usage")
        return lines.joined(separator: "\n")
    }
}

/// One critter with its usage pill and plan, underneath it or (top row) above it.
private struct MascotColumn: View {
    /// Which layer of the formation to draw.
    enum Part { case figure, labels, whole }

    /// Accounts are passed by reference, which SwiftUI can't see change, so it would
    /// skip redrawing this view when new usage arrives. Observing the store (which
    /// forwards every account's changes) redraws it on each refresh.
    @EnvironmentObject private var store: UsageStore
    let account: AccountSession?
    let spot: CritterFormation.Spot
    let isOpen: Bool
    let paused: Bool
    let scale: CGFloat
    let grows: Bool
    /// Claude Code is signed in with this account: soft glow and badge.
    let isClaudeCode: Bool
    var part: Part = .whole

    /// Critter, pill and plan, in unscaled points.
    static let height: CGFloat = 86

    var body: some View {
        let width = MascotRenderer.pointSize.width * scale
        VStack(spacing: 4 * scale) {
            if spot.labelsAbove {
                labels
                figure
            } else {
                figure
                labels
            }
        }
        // Lay out at the critter's size so the formation lines up; pills may overhang.
        .frame(width: width, height: Self.height * scale, alignment: spot.labelsAbove ? .bottom : .top)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var figure: some View {
        let size = CGSize(width: MascotRenderer.pointSize.width * scale, height: MascotRenderer.pointSize.height * scale)
        if part == .labels {
            Color.clear.frame(width: size.width, height: size.height)
        } else {
            PixelMascot(
                mood: MascotMood(account: account),
                lookingAround: account?.isRefreshing ?? false,
                paused: paused,
                leftGrip: spot.leftGrip,
                rightGrip: spot.rightGrip,
                gaze: spot.gaze,
                highlighted: isClaudeCode
            )
            .frame(width: size.width, height: size.height)
            .scaleEffect(grows ? 1.06 : 1, anchor: .bottom)
        }
    }

    @ViewBuilder
    private var labels: some View {
        if part != .figure {
            VStack(spacing: 0) {
                UsagePill(account: account, isOpen: isOpen, scale: scale)
                    .fixedSize()
                planCaption
                    .fixedSize()
            }
        }
    }

    @ViewBuilder
    private var planCaption: some View {
        if let account {
            HStack(spacing: 3 * scale) {
                if isClaudeCode {
                    Image(systemName: "terminal.fill")
                        .foregroundStyle(Theme.claudeCode)
                }
                Text(account.isSignedIn ? (account.snapshot?.planName ?? " ") : "Signed out")
                    .foregroundStyle(account.isSignedIn ? Theme.claude : Color.secondary)
            }
            .font(.system(size: 9.5 * scale, weight: .semibold, design: .rounded))
            .padding(.top, 2 * scale)
        }
    }
}

private struct UsagePill: View {
    /// Redraw on every refresh (see `MascotColumn.store`).
    @EnvironmentObject private var store: UsageStore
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
    @EnvironmentObject private var store: UsageStore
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
            if showsLabel || store.isClaudeCodeAccount(account) {
                HStack(spacing: 6) {
                    if showsLabel {
                        Text(account.displayLabel)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if store.isClaudeCodeAccount(account) { ClaudeCodeBadge() }
                }
            }
        }

        AccountUsageContent(account: account, compact: true)

        if account.isSignedIn {
            UpdatedLabel(account: account, size: 10.5)
                .foregroundStyle(.tertiary)
        }
    }
}
