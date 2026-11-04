import SwiftUI

struct PopoverView: View {
    @EnvironmentObject private var store: UsageStore
    @State private var showingSettings = false

    var body: some View {
        Group {
            if !store.isSignedIn {
                SignInView()
            } else if showingSettings {
                SettingsView { withAnimation(.snappy) { showingSettings = false } }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                main
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .frame(width: 340)
        .onAppear { store.refreshIfStale() }
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                ClaudeMark()
                Text("Your usage")
                    .font(.system(size: 15, weight: .semibold))
                if let plan = store.snapshot?.planName {
                    PlanBadge(plan: plan)
                }
                Spacer()
                RefreshButton()
            }

            if let snapshot = store.snapshot {
                if let warning = UsageFormat.paceWarning(for: snapshot) {
                    PaceBanner(text: warning)
                }
                UsageRows(snapshot: snapshot)
            } else {
                SkeletonRows()
            }

            if case .error(let message) = store.status {
                ErrorBanner(text: message)
            }

            Divider()
            footer
        }
        .padding(18)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            TimelineView(.everyMinute) { _ in
                Text(updatedText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            DesktopWidgetToggle()
            IconButton(systemName: "gearshape", size: 24, help: "Settings") {
                withAnimation(.snappy) { showingSettings = true }
            }
            IconButton(systemName: "power", size: 24, help: "Quit") {
                NSApp.terminate(nil)
            }
        }
    }

    private var updatedText: String {
        if store.isRefreshing { return "Updating…" }
        guard let fetched = store.snapshot?.fetchedAt else { return "Not updated yet" }
        if Date.now.timeIntervalSince(fetched) < 60 { return "Updated just now" }
        return "Updated \(fetched.formatted(.relative(presentation: .named)))"
    }
}

struct DesktopWidgetToggle: View {
    @AppStorage(Prefs.desktopWidgetEnabled) private var enabled = false

    var body: some View {
        IconButton(
            systemName: enabled ? "rectangle.on.rectangle.fill" : "rectangle.on.rectangle",
            size: 24,
            help: enabled ? "Hide desktop widget" : "Show desktop widget",
            tint: enabled ? Theme.claude : .primary
        ) {
            enabled.toggle()
            DesktopWidgetController.shared.syncWithPreferences()
        }
    }
}
