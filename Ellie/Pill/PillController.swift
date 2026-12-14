import AppKit
import SwiftUI

/// The small floating capsule that shows when Ellie is listening or
/// thinking. It fades in and out. It sits at your Ellie spot (bottom middle,
/// or the middle of the left or right edge); drag it to move it there.
///
/// It's a "panel", a special kind of window that floats above other apps and
/// never takes focus, so your cursor stays in the app you're typing into.
final class PillController {
    private let panel: NSPanel
    private let pillView = DragHostingView(rootView: PillView(state: .listening))
    private let targets = FloatingSpotTargets()
    /// What the pill last showed, to redraw it after a move.
    private var state: AppState.Dictation = .idle
    /// Where the mouse grabbed the pill, relative to its corner.
    private var grabOffset: CGSize = .zero
    private let noticeView = FirstClickHostingView(rootView: PillNoticeView(text: ""))
    private var noticeTimer: Task<Void, Never>?
    /// Bigger than the capsule itself, so its shadow has room. Upright on the side edges.
    private var size: CGSize {
        FloatingSpot.saved.isSide ? CGSize(width: 64, height: 160) : CGSize(width: 160, height: 64)
    }
    /// True while the pill is on screen or fading in.
    private var isShowing = false

    init() {
        panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: CGSize(width: 160, height: 64)),   // resized when shown
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        // Show on every desktop Space, and on top of full-screen apps.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = pillView

        pillView.onDragStart = { [weak self] mouse in self?.dragStarted(at: mouse) }
        pillView.onDragMove = { [weak self] mouse in self?.dragMoved(to: mouse) }
        pillView.onDragEnd = { [weak self] mouse in self?.dragEnded(at: mouse) }
    }

    func update(for state: AppState.Dictation) {
        switch state {
        case .listening, .transcribing:
            self.state = state
            noticeTimer?.cancel()
            panel.ignoresMouseEvents = false   // so you can drag it
            pillView.rootView = PillView(state: state, vertical: FloatingSpot.saved.isSide)
            if panel.contentView !== pillView {
                isShowing = false
                panel.contentView = pillView
            }
            show(size: size)
        default:
            hide()
        }
    }

    /// Shows a short message for a few seconds, then fades away.
    /// With `action`, the message gets a button (like Undo) that runs it and
    /// closes the message. The panel then takes clicks, without bringing
    /// Ellie forward, so your cursor stays where it was.
    func showNotice(_ text: String, action: (title: String, run: () -> Void)? = nil,
                    for duration: Duration = .seconds(3)) {
        noticeTimer?.cancel()
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        noticeView.rootView = PillNoticeView(
            text: text,
            actionTitle: action?.title,
            action: action.map { action in { [weak self] in
                // Close the message first: the action may show the pill again
                // (Undo resumes listening), and that must stay on screen.
                self?.noticeTimer?.cancel()
                self?.hide()
                action.run()
            } },
            seconds: seconds
        )
        panel.ignoresMouseEvents = action == nil
        // Messages stay level, even on the side edges, so they're easy to read.
        let width = max(160, noticeView.fittingSize.width + 24)
        panel.contentView = noticeView
        isShowing = false
        show(size: CGSize(width: width, height: 64))
        noticeTimer = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard let self, !Task.isCancelled else { return }
            self.hide()
        }
    }

    private func show(size: CGSize) {
        guard !isShowing else { return }
        isShowing = true
        guard let visible = currentScreen()?.visibleFrame else { return }
        panel.setFrame(CGRect(origin: origin(for: size, on: visible), size: size), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        fade(to: 1, duration: 0.12)
    }

    /// The screen your mouse is on, so it appears where you're working.
    private func currentScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
    }

    /// At the spot, moved along the edge if the meeting widget is already there.
    private func origin(for size: CGSize, on visible: NSRect) -> CGPoint {
        let spot = FloatingSpot.saved
        var stacked: CGFloat = 0
        if MeetingWidget.isOnScreen {
            let widget = MeetingWidget.size(at: spot)
            stacked = spot.isSide ? widget.height / 2 + size.height / 2 : widget.height - 8
        }
        return spot.origin(for: size, on: visible, stacked: stacked)
    }

    // MARK: Dragging to another spot

    private func dragStarted(at mouse: CGPoint) {
        grabOffset = CGSize(width: mouse.x - panel.frame.minX, height: mouse.y - panel.frame.minY)
        guard let screen = currentScreen() else { return }
        targets.show(on: screen)
        targets.highlight(FloatingSpot.nearest(to: mouse, on: screen.visibleFrame))
    }

    private func dragMoved(to mouse: CGPoint) {
        panel.setFrameOrigin(CGPoint(x: mouse.x - grabOffset.width, y: mouse.y - grabOffset.height))
        if let screen = currentScreen() {
            targets.highlight(FloatingSpot.nearest(to: mouse, on: screen.visibleFrame))
        }
    }

    /// Snaps to the nearest spot, and remembers it.
    private func dragEnded(at mouse: CGPoint) {
        targets.hide()
        guard let visible = currentScreen()?.visibleFrame else { return }
        FloatingSpot.saved = FloatingSpot.nearest(to: mouse, on: visible)
        let newSize = size
        pillView.rootView = PillView(state: state, vertical: FloatingSpot.saved.isSide)
        let frame = CGRect(origin: origin(for: newSize, on: visible), size: newSize)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().setFrame(frame, display: true)
        }
    }

    private func hide() {
        guard isShowing else { return }
        isShowing = false
        fade(to: 0, duration: 0.2) { [weak self] in
            // Only take it off screen if it wasn't shown again meanwhile.
            guard let self, !self.isShowing else { return }
            self.panel.orderOut(nil)
        }
    }

    private func fade(to alpha: CGFloat, duration: TimeInterval, then done: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            panel.animator().alphaValue = alpha
        } completionHandler: {
            MainActor.assumeIsolated { done?() }
        }
    }
}

/// Takes a click even though the pill never becomes the active window, so a
/// button like Undo works on the first click and your cursor stays in the
/// app you were typing in.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
