import AppKit
import SwiftUI

/// The small floating capsule near the bottom of the screen that shows when
/// Ellie is listening or thinking. It fades in and out.
///
/// It's a "panel", a special kind of window that floats above other apps,
/// never takes focus (so your cursor stays in the app you're typing into),
/// and lets clicks pass straight through it.
final class PillController {
    private let panel: NSPanel
    private let pillView = NSHostingView(rootView: PillView(state: .listening))
    /// Bigger than the capsule itself, so its shadow has room.
    private let size = CGSize(width: 160, height: 64)
    /// Distance from the bottom of the screen (above the Dock).
    private let bottomMargin: CGFloat = 64
    /// True while the pill is on screen or fading in.
    private var isShowing = false

    init() {
        panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: size),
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
    }

    func update(for state: AppState.Dictation) {
        switch state {
        case .listening, .transcribing:
            pillView.rootView = PillView(state: state)
            show()
        default:
            hide()
        }
    }

    private func show() {
        guard !isShowing else { return }
        isShowing = true
        // Use the screen your mouse is on, so it appears where you're working.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let origin = CGPoint(x: visible.midX - size.width / 2, y: visible.minY + bottomMargin)
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        fade(to: 1, duration: 0.12)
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
