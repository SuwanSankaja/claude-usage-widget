import AppKit
import SwiftUI

@MainActor
final class WidgetState: ObservableObject {
    /// The card is in the layout (the window is at its expanded size).
    @Published var expanded = false
    /// The card is shown. It fades in after the window grows and out before it shrinks.
    @Published var cardVisible = false
    @Published var pinned = false
    @Published var animationPaused = false
    /// Horizontal offset that keeps the mascot in place when the card is nudged on screen.
    @Published var mascotShift: CGFloat = 0
}

/// Owns the floating mascot panel: placement, hover/click expansion and pausing
/// the animation whenever nobody can see it.
@MainActor
final class DesktopWidgetController {
    static let shared = DesktopWidgetController()

    let state = WidgetState()
    private var panel: WidgetPanel?
    private var hoverRelay: HoverRelay?
    private var sizeObservation: NSKeyValueObservation?
    private var pendingHover: Task<Void, Never>?
    private var pendingCollapse: Task<Void, Never>?
    private var screensAsleep = false

    private static let anchorKey = "mascotTopCenter"

    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: Prefs.desktopWidgetEnabled) else {
            panel?.orderOut(nil)
            updatePaused()
            return
        }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.level = defaults.bool(forKey: Prefs.widgetFloatsOnTop)
            ? .floating
            : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.orderFrontRegardless()
        updatePaused()
    }

    // MARK: - Expansion

    func toggleFromClick() {
        pendingHover?.cancel()
        if state.cardVisible && state.pinned {
            state.pinned = false
            setExpanded(false)
        } else {
            state.pinned = true
            setExpanded(true)
        }
    }

    private func hoverChanged(_ inside: Bool) {
        pendingHover?.cancel()
        if inside && state.cardVisible { return }
        if !inside && (state.pinned || !state.cardVisible) { return }
        let delay: Duration = inside ? .milliseconds(300) : .milliseconds(600)
        pendingHover = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.setExpanded(inside)
        }
    }

    private func setExpanded(_ expanded: Bool) {
        guard let panel else { return }
        if expanded {
            pendingCollapse?.cancel()
            pendingCollapse = nil
            if !state.expanded {
                // Grow the window first (the card is still invisible)…
                let layout = expandedLayout(for: panel)
                panel.expandedLeft = layout.left
                panel.mascotShift = layout.shift
                panel.isExpanded = true
                state.mascotShift = layout.shift
                state.expanded = true
            }
            // …then ease the card in on the next frame.
            Task { @MainActor in
                withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { self.state.cardVisible = true }
            }
            UsageStore.shared.refreshIfStale(maxAge: 120)
        } else {
            guard state.expanded, pendingCollapse == nil else { return }
            // Fade the card out fully before the window shrinks around the mascot.
            withAnimation(.easeIn(duration: 0.18)) { state.cardVisible = false }
            pendingCollapse = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, !Task.isCancelled else { return }
                self.pendingCollapse = nil
                panel.expandedLeft = nil
                panel.mascotShift = 0
                panel.isExpanded = false
                self.state.mascotShift = 0
                self.state.expanded = false
            }
        }
    }

    /// Centers the card under the mascot when it fits; otherwise lines the card up
    /// with the mascot's outer edge, like a dropdown anchored to its button.
    /// The mascot itself never moves.
    private func expandedLayout(for panel: WidgetPanel) -> (left: CGFloat, shift: CGFloat) {
        let anchorX = panel.frame.midX
        let collapsedHalf = panel.frame.width / 2
        let width = MascotWidgetView.expandedWidth
        var left = anchorX - width / 2
        if let visible = (panel.screen ?? NSScreen.main)?.visibleFrame {
            if left + width > visible.maxX {
                left = anchorX + collapsedHalf - width   // right edges line up
            } else if left < visible.minX {
                left = anchorX - collapsedHalf           // left edges line up
            }
        }
        return (left, anchorX - (left + width / 2))
    }

    // MARK: - Panel

    private func makePanel() -> WidgetPanel {
        let host = NSHostingController(
            rootView: MascotWidgetView(state: state).environmentObject(UsageStore.shared)
        )
        host.sizingOptions = [.preferredContentSize]
        host.view.wantsLayer = true
        host.view.layer?.backgroundColor = .clear

        let relay = HoverRelay { [weak self] inside in self?.hoverChanged(inside) }
        host.view.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: relay,
            userInfo: nil
        ))
        hoverRelay = relay

        // NSHostingController doesn't always resize a non-activating panel when its
        // content grows (e.g. the sign-in card gaining a line), which squeezed the
        // text. Apply every size SwiftUI settles on to the window ourselves.
        sizeObservation = host.observe(\.preferredContentSize, options: [.new]) { [weak self] _, change in
            guard let size = change.newValue else { return }
            Task { @MainActor in self?.resizeWindow(toContent: size) }
        }

        let panel = WidgetPanel(
            contentRect: NSRect(x: 0, y: 0, width: 90, height: 90),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // drawn by SwiftUI so the transparent margin stays clean
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        if let saved = UserDefaults.standard.string(forKey: Self.anchorKey) {
            panel.restingTopCenter = NSPointFromString(saved)
        } else if let visible = NSScreen.main?.visibleFrame {
            panel.restingTopCenter = NSPoint(x: visible.maxX - 80, y: visible.maxY - 16)
        }
        panel.onDragEnded = { topCenter in
            UserDefaults.standard.set(NSStringFromPoint(topCenter), forKey: Self.anchorKey)
        }
        panel.keepsTopCenter = true
        panel.setFrame(panel.frame, display: false, forceReposition: true)

        let center = NotificationCenter.default
        center.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak panel] _ in
            MainActor.assumeIsolated { panel?.windowMoved() }
        }
        center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePaused() }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for (name, asleep) in [
            (NSWorkspace.screensDidSleepNotification, true),
            (NSWorkspace.screensDidWakeNotification, false),
            (NSWorkspace.sessionDidResignActiveNotification, true),
            (NSWorkspace.sessionDidBecomeActiveNotification, false),
        ] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.screensAsleep = asleep
                    self?.updatePaused()
                }
            }
        }
        return panel
    }

    private func resizeWindow(toContent size: NSSize) {
        guard let panel, size.width > 0, size.height > 0 else { return }
        let current = panel.contentRect(forFrameRect: panel.frame).size
        if abs(size.width - current.width) > 0.5 || abs(size.height - current.height) > 0.5 {
            panel.setContentSize(size)
        }
    }

    private func updatePaused() {
        let visible = panel.map { $0.isVisible && $0.occlusionState.contains(.visible) } ?? false
        let paused = screensAsleep || !visible
        if state.animationPaused != paused { state.animationPaused = paused }
    }
}

/// Borderless panel that can be dragged from anywhere and keeps the mascot's
/// top-center point fixed while the card expands and collapses.
final class WidgetPanel: NSPanel {
    var isExpanded = false
    var keepsTopCenter = false
    var restingTopCenter: NSPoint?
    /// Left edge chosen for the expanded card, so it lines up with the mascot.
    var expandedLeft: CGFloat?
    /// The mascot's horizontal offset from the window's center while expanded.
    var mascotShift: CGFloat = 0
    var onDragEnded: ((NSPoint) -> Void)?
    private var mouseDown: NSEvent?
    /// True while we move the window ourselves, so that isn't mistaken for a user drag.
    private var isRepositioning = false

    /// Called on every window move. Moves made by the user become the mascot's new home.
    func windowMoved() {
        guard keepsTopCenter, !isRepositioning else { return }
        if isExpanded { expandedLeft = frame.minX }
        let topCenter = NSPoint(x: frame.midX + mascotShift, y: frame.maxY)
        restingTopCenter = topCenter
        onDragEnded?(topCenter)
    }

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            mouseDown = event
        case .leftMouseDragged:
            if let down = mouseDown {
                let dx = event.locationInWindow.x - down.locationInWindow.x
                let dy = event.locationInWindow.y - down.locationInWindow.y
                if hypot(dx, dy) > 3 {
                    mouseDown = nil
                    // Hands the drag to the window server and returns right away; the new
                    // position is picked up in `windowMoved()` once the window actually moves.
                    performDrag(with: down)
                    return
                }
            }
        case .leftMouseUp:
            mouseDown = nil
        default:
            break
        }
        super.sendEvent(event)
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        setFrame(frameRect, display: flag, forceReposition: false)
    }

    func setFrame(_ frameRect: NSRect, display flag: Bool, forceReposition: Bool) {
        guard keepsTopCenter, forceReposition || frameRect.size != frame.size else {
            super.setFrame(frameRect, display: flag)
            return
        }
        // Collapsing returns to where the user left the mascot, even if expanding had to nudge it on screen.
        let anchor = (isExpanded ? nil : restingTopCenter) ?? NSPoint(x: frame.midX, y: frame.maxY)
        var rect = frameRect
        rect.origin = NSPoint(x: anchor.x - rect.width / 2, y: anchor.y - rect.height)
        if isExpanded, let expandedLeft { rect.origin.x = expandedLeft }
        if let visible = (screen ?? NSScreen.main)?.visibleFrame {
            rect.origin.x = min(max(rect.minX, visible.minX), visible.maxX - rect.width)
            rect.origin.y = min(rect.minY, visible.maxY - rect.height)
            rect.origin.y = max(rect.minY, visible.minY)
        }
        isRepositioning = true
        super.setFrame(rect, display: flag)
        isRepositioning = false
    }
}

private final class HoverRelay: NSResponder {
    private let handler: (Bool) -> Void

    init(handler: @escaping (Bool) -> Void) {
        self.handler = handler
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func mouseEntered(with event: NSEvent) { handler(true) }
    override func mouseExited(with event: NSEvent) { handler(false) }
}
