import AppKit
import SwiftUI

enum Theme {
    static let claude = Color(red: 0.851, green: 0.467, blue: 0.341) // #D97757

    static func barColors(for percent: Double) -> [Color] {
        switch percent {
        case 90...: [Color(red: 0.98, green: 0.45, blue: 0.45), Color(red: 0.86, green: 0.15, blue: 0.15)]
        case 75..<90: [Color(red: 0.99, green: 0.73, blue: 0.35), Color(red: 0.92, green: 0.45, blue: 0.10)]
        default: [Color(red: 0.38, green: 0.65, blue: 0.98), Color(red: 0.15, green: 0.39, blue: 0.92)]
        }
    }
}

// MARK: - Bars and rows

struct UsageBar: View {
    var percent: Double
    var height: CGFloat = 6
    @State private var appeared = false

    var body: some View {
        let colors = Theme.barColors(for: percent)
        GeometryReader { geo in
            let fraction = CGFloat(min(max(percent, 0), 100) / 100)
            let width = percent > 0 ? max(height, geo.size.width * fraction * (appeared ? 1 : 0)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: width)
                    .shadow(color: colors[1].opacity(0.45), radius: 4)
            }
        }
        .frame(height: height)
        .animation(.spring(response: 0.7, dampingFraction: 0.8), value: percent)
        .onAppear {
            withAnimation(.spring(response: 0.9, dampingFraction: 0.8).delay(0.05)) { appeared = true }
        }
    }
}

struct UsageRow: View {
    let title: String
    let window: UsageWindow?
    var compact = false
    @AppStorage(Prefs.showRemaining) private var showRemaining = false
    @State private var hovering = false

    var body: some View {
        let percent = window?.utilization ?? 0
        VStack(alignment: .leading, spacing: compact ? 5 : 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: compact ? 12 : 13, weight: .semibold))
                Spacer()
                Button {
                    withAnimation(.snappy) { showRemaining.toggle() }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(UsageFormat.percentLabel(percent, remaining: showRemaining))
                            .font(.system(size: compact ? 15 : 17, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: percent))
                        Text(showRemaining ? "left" : "used")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Click to switch between used and remaining")
            }
            UsageBar(percent: percent, height: compact ? 5 : 6)
            Text(hovering ? UsageFormat.countdown(window?.resetsAt) : UsageFormat.resetText(window?.resetsAt))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
                .id(hovering)
        }
        .contentShape(Rectangle())
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.15)) { hovering = inside }
        }
    }
}

/// Rows for every limit the account currently reports.
struct UsageRows: View {
    let snapshot: UsageSnapshot
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 12 : 16) {
            UsageRow(title: "Current session", window: snapshot.session, compact: compact)
            UsageRow(title: "This week", window: snapshot.weekly, compact: compact)
            if let opus = snapshot.weeklyOpus {
                UsageRow(title: "This week · Opus", window: opus, compact: compact)
            }
            if let sonnet = snapshot.weeklySonnet {
                UsageRow(title: "This week · Sonnet", window: sonnet, compact: compact)
            }
        }
    }
}

struct SkeletonRows: View {
    @State private var pulse = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: 3).frame(width: 110, height: 10)
                    Capsule().frame(height: 6)
                    RoundedRectangle(cornerRadius: 3).frame(width: 80, height: 8)
                }
            }
        }
        .foregroundStyle(Color.primary.opacity(pulse ? 0.06 : 0.12))
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever()) { pulse = true }
        }
    }
}

// MARK: - Header bits

struct ClaudeMark: View {
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(LinearGradient(
                colors: [Theme.claude.opacity(0.95), Color(red: 0.76, green: 0.37, blue: 0.25)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ))
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: "chart.bar.fill")
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundStyle(.white)
                    .rotationEffect(.degrees(90))
                    .scaleEffect(x: -1)
            )
    }
}

struct PlanBadge: View {
    let plan: String

    var body: some View {
        Text(plan)
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .foregroundStyle(Theme.claude)
            .background(Capsule().fill(Theme.claude.opacity(0.16)))
    }
}

struct RefreshButton: View {
    @EnvironmentObject private var store: UsageStore
    var size: CGFloat = 26

    var body: some View {
        IconButton(systemName: "arrow.clockwise", size: size, help: "Refresh now") {
            store.refresh()
        }
        .symbolEffect(.rotate, options: .repeating, isActive: store.isRefreshing)
        .disabled(store.isRefreshing || !store.isSignedIn)
    }
}

struct IconButton: View {
    let systemName: String
    var size: CGFloat = 26
    var help: String = ""
    var tint: Color = .primary
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(tint.opacity(hovering ? 1 : 0.75))
                .frame(width: size, height: size)
                .background(Circle().fill(Color.primary.opacity(hovering ? 0.12 : 0.06)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { inside in withAnimation(.easeOut(duration: 0.12)) { hovering = inside } }
    }
}

struct PaceBanner: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("**Heads up.** \(text)")
                .font(.system(size: 11.5))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.orange.opacity(0.25)))
    }
}

struct ErrorBanner: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "wifi.exclamationmark")
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(2)
    }
}

// MARK: - Menu bar

struct MenuBarLabel: View {
    let snapshot: UsageSnapshot?
    let showPercent: Bool

    var body: some View {
        Image(nsImage: MenuBarIcon.make(
            session: snapshot?.session?.utilization ?? 0,
            weekly: snapshot?.weekly?.utilization ?? 0,
            dimmed: snapshot == nil
        ))
        if showPercent, let session = snapshot?.session {
            Text(UsageFormat.percentLabel(session.utilization, remaining: false))
        }
    }
}

/// Two tiny bars (session on top, week below) drawn as a template image.
enum MenuBarIcon {
    static func make(session: Double, weekly: Double, dimmed: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 14), flipped: false) { _ in
            func bar(y: CGFloat, percent: Double) {
                let rect = NSRect(x: 1, y: y, width: 16, height: 4)
                NSColor.black.withAlphaComponent(0.3).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).fill()
                let fraction = min(max(percent, 0), 100) / 100
                guard fraction > 0 else { return }
                var fill = rect
                fill.size.width = max(4, rect.width * fraction)
                NSColor.black.withAlphaComponent(dimmed ? 0.5 : 1).setFill()
                NSBezierPath(roundedRect: fill, xRadius: 2, yRadius: 2).fill()
            }
            bar(y: 8, percent: session)
            bar(y: 2, percent: weekly)
            return true
        }
        image.isTemplate = true
        return image
    }
}

// MARK: - Glass background

extension View {
    @ViewBuilder
    func widgetBackground(cornerRadius: CGFloat = 22) -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            self
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12))
                )
        }
    }
}
