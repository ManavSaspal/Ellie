import AppKit
import SwiftUI

/// Where Ellie's floating bits sit on screen: the dictation pill and its
/// messages, the meeting widget and the call prompt. The bottom middle, or
/// the middle of the left or right edge. Drag the pill to change it.
enum FloatingSpot: String, CaseIterable {
    case bottom, left, right

    /// Saved between launches.
    static var saved: FloatingSpot {
        get { FloatingSpot(rawValue: UserDefaults.standard.string(forKey: "floatingSpot") ?? "") ?? .bottom }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "floatingSpot")
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    /// Posted when you drag the pill to a different spot, so the meeting
    /// widget can move with it.
    static let changed = Notification.Name("EllieFloatingSpotChanged")

    /// On the left or right edge, things stand upright.
    var isSide: Bool { self != .bottom }

    /// Gap from the bottom of the screen (above the Dock) or from the edge.
    private static let bottomMargin: CGFloat = 64
    private static let edgeMargin: CGFloat = 6

    /// Where a panel of `size` goes at this spot. `stacked` moves it along
    /// the edge (up, at the bottom; up, on the sides) to make room for
    /// something already there, like the meeting widget.
    func origin(for size: CGSize, on screen: NSRect, stacked: CGFloat = 0) -> CGPoint {
        switch self {
        case .bottom:
            CGPoint(x: screen.midX - size.width / 2, y: screen.minY + Self.bottomMargin + stacked)
        case .left:
            CGPoint(x: screen.minX + Self.edgeMargin, y: screen.midY - size.height / 2 + stacked)
        case .right:
            CGPoint(x: screen.maxX - size.width - Self.edgeMargin, y: screen.midY - size.height / 2 + stacked)
        }
    }

    /// The middle of this spot, where its drop target is drawn while dragging.
    func anchor(on screen: NSRect) -> CGPoint {
        switch self {
        case .bottom: CGPoint(x: screen.midX, y: screen.minY + Self.bottomMargin + 32)
        case .left: CGPoint(x: screen.minX + 38, y: screen.midY)
        case .right: CGPoint(x: screen.maxX - 38, y: screen.midY)
        }
    }

    /// The spot closest to where you let go.
    static func nearest(to point: CGPoint, on screen: NSRect) -> FloatingSpot {
        allCases.min { a, b in
            hypot(a.anchor(on: screen).x - point.x, a.anchor(on: screen).y - point.y)
                < hypot(b.anchor(on: screen).x - point.x, b.anchor(on: screen).y - point.y)
        } ?? .bottom
    }
}

/// The three white circles shown while you drag the pill, like Wispr Flow:
/// one at each spot, the nearest one brighter. A see-through panel over the
/// whole screen that never takes clicks.
final class FloatingSpotTargets {
    private var panel: NSPanel?
    private let model = TargetsModel()

    func show(on screen: NSScreen) {
        if panel == nil {
            let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: true)
            panel.isFloatingPanel = true
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.contentView = NSHostingView(rootView: TargetsView(model: model))
            self.panel = panel
        }
        guard let panel else { return }
        panel.setFrame(screen.frame, display: false)
        // Points in the panel's own coordinates, flipped for SwiftUI (y down).
        let frame = screen.frame
        model.points = Dictionary(uniqueKeysWithValues: FloatingSpot.allCases.map { spot in
            let p = spot.anchor(on: screen.visibleFrame)
            return (spot, CGPoint(x: p.x - frame.minX, y: frame.maxY - p.y))
        })
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 }
    }

    func highlight(_ spot: FloatingSpot) {
        model.nearest = spot
    }

    func hide() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 0 } completionHandler: {
            MainActor.assumeIsolated { panel.orderOut(nil) }
        }
    }
}

@Observable
private final class TargetsModel {
    var points: [FloatingSpot: CGPoint] = [:]
    var nearest: FloatingSpot?
}

private struct TargetsView: View {
    let model: TargetsModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(FloatingSpot.allCases, id: \.self) { spot in
                if let point = model.points[spot] {
                    let isNearest = model.nearest == spot
                    Circle()
                        .fill(Color.white.opacity(isNearest ? 0.95 : 0.55))
                        .frame(width: isNearest ? 60 : 50, height: isNearest ? 60 : 50)
                        .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                        .position(point)
                        .animation(.easeOut(duration: 0.12), value: isNearest)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A view you can drag: reports where the mouse is, in screen coordinates.
/// Takes the first click without making Ellie the active app.
final class DragHostingView<Content: View>: NSHostingView<Content> {
    var onDragStart: (CGPoint) -> Void = { _ in }
    var onDragMove: (CGPoint) -> Void = { _ in }
    var onDragEnd: (CGPoint) -> Void = { _ in }
    private var dragging = false
    private var pressedAt: CGPoint?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        pressedAt = NSEvent.mouseLocation
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        let point = NSEvent.mouseLocation
        guard let start = pressedAt else { return }
        if !dragging {
            // A few points of slack, so a shaky click isn't a drag.
            guard hypot(point.x - start.x, point.y - start.y) > 3 else { return }
            dragging = true
            onDragStart(start)
        }
        onDragMove(point)
    }

    override func mouseUp(with event: NSEvent) {
        if dragging { onDragEnd(NSEvent.mouseLocation) }
        dragging = false
        pressedAt = nil
    }
}
