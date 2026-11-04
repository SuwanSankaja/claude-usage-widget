import SwiftUI

struct DesktopWidgetView: View {
    @EnvironmentObject private var store: UsageStore
    @AppStorage(Prefs.desktopWidgetEnabled) private var enabled = false
    @AppStorage(Prefs.widgetFloatsOnTop) private var floatsOnTop = false
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
                ClaudeMark(size: 18)
                Text("Claude usage")
                    .font(.system(size: 12.5, weight: .semibold))
                if let plan = store.snapshot?.planName {
                    PlanBadge(plan: plan)
                }
                Spacer()
                RefreshButton(size: 22)
                    .opacity(hovering || store.isRefreshing ? 1 : 0)
            }

            if let snapshot = store.snapshot {
                UsageRows(snapshot: snapshot, compact: true)
            } else {
                SkeletonRows()
            }

            if case .error(let message) = store.status {
                ErrorBanner(text: message)
            }
        }
        .padding(16)
        .frame(width: 280)
        .widgetBackground()
        .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
        .padding(10) // room for the shadow
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.2)) { hovering = inside }
            if inside { store.refreshIfStale(maxAge: 120) }
        }
        .contextMenu {
            Button("Refresh now") { store.refresh() }
            Toggle("Keep above other windows", isOn: $floatsOnTop)
            Divider()
            Button("Hide widget") { enabled = false }
        }
        .onChange(of: floatsOnTop) { DesktopWidgetController.shared.syncWithPreferences() }
        .onChange(of: enabled) { DesktopWidgetController.shared.syncWithPreferences() }
    }
}
