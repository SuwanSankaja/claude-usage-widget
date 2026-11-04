import SwiftUI

/// Always-visible mascot with a small usage pill; expands into the full card on hover or click.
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

    var body: some View {
        VStack(spacing: 8) {
            VStack(spacing: 4 * mascotScale) {
                PixelMascot(
                    mood: MascotMood(store: store),
                    lookingAround: store.isRefreshing,
                    paused: !animate || state.animationPaused
                )
                .frame(width: MascotRenderer.pointSize.width * mascotScale, height: MascotRenderer.pointSize.height * mascotScale)
                .scaleEffect(state.cardVisible ? 1.06 : 1, anchor: .bottom)

                UsagePill(pinned: state.pinned, scale: mascotScale)
            }
            .contentShape(Rectangle())
            .onTapGesture { DesktopWidgetController.shared.toggleFromClick() }
            .help(state.pinned ? "Click to collapse" : "Click to keep open")
            .offset(x: state.mascotShift)

            // Stays in the layout while it fades, so the window only resizes when it's invisible.
            if state.expanded {
                ExpandedCard(state: state)
                    .opacity(state.cardVisible ? 1 : 0)
                    .scaleEffect(state.cardVisible ? 1 : 0.94, anchor: .top)
                    .offset(y: state.cardVisible ? 0 : -6)
                    .allowsHitTesting(state.cardVisible)
            }
        }
        .padding(Self.outerPadding)
        .fixedSize()
        .contextMenu {
            Button("Refresh now") { store.refresh() }
            Button(state.pinned ? "Collapse" : "Keep open") { DesktopWidgetController.shared.toggleFromClick() }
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
}

private struct UsagePill: View {
    @EnvironmentObject private var store: UsageStore
    let pinned: Bool
    var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: 5 * scale) {
            if let session = store.snapshot?.session {
                Circle()
                    .fill(Theme.barColors(for: session.utilization)[1])
                    .frame(width: 6 * scale, height: 6 * scale)
                Text(UsageFormat.percentLabel(session.utilization, remaining: false))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: session.utilization))
            } else {
                Text(store.isSignedIn ? "…" : "Sign in")
            }
            if pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 8 * scale))
                    .foregroundStyle(Theme.claude)
            }
        }
        .font(.system(size: 11 * scale, weight: .semibold, design: .rounded))
        .padding(.horizontal, 9 * scale)
        .padding(.vertical, 3 * scale)
        .widgetBackground(cornerRadius: 10 * scale)
    }
}

private struct ExpandedCard: View {
    @EnvironmentObject private var store: UsageStore
    @ObservedObject var state: WidgetState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
                Text("Your usage")
                    .font(.system(size: 13, weight: .semibold))
                if let plan = store.snapshot?.planName {
                    PlanBadge(plan: plan)
                }
                Spacer()
                if store.isSignedIn {
                    RefreshButton(size: 22)
                }
            }

            if !store.isSignedIn {
                signIn
            } else if let snapshot = store.snapshot {
                if let warning = UsageFormat.paceWarning(for: snapshot) {
                    PaceBanner(text: warning)
                }
                UsageRows(snapshot: snapshot, compact: true)
            } else {
                SkeletonRows()
            }

            if case .error(let message) = store.status {
                ErrorBanner(text: message)
            }

            if store.isSignedIn {
                TimelineView(.everyMinute) { _ in
                    Text(updatedText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(16)
        .frame(width: MascotWidgetView.cardWidth)
        .widgetBackground()
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }

    private var signIn: some View {
        VStack(alignment: .leading, spacing: 10) {
            if case .signedOut(let reason?) = store.status {
                Text(reason).font(.system(size: 11)).foregroundStyle(.orange)
            } else {
                Text("Sign in to see your session and weekly limits.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            SignInOptions()
        }
    }

    private var updatedText: String {
        if store.isRefreshing { return "Updating…" }
        guard let fetched = store.snapshot?.fetchedAt else { return "Not updated yet" }
        if Date.now.timeIntervalSince(fetched) < 60 { return "Updated just now" }
        return "Updated \(fetched.formatted(.relative(presentation: .named)))"
    }
}
