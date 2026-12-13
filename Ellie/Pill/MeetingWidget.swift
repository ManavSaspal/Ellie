import AppKit
import SwiftUI

/// A small floating capsule on the right edge of the screen while a meeting
/// records, Granola style: Ellie's mark and bars that move with the voices.
/// Click it to open your notes; hover to reveal a stop button. Drag it
/// anywhere. It hides while Ellie's own window is in front.
final class MeetingWidget {
    private var panel: NSPanel?
    var onOpen: () -> Void = {}
    var onEnd: () -> Void = {}

    var isShowing: Bool { panel != nil }

    func show() {
        guard panel == nil else { return }
        let size = CGSize(width: 64, height: 168)
        let panel = DraggablePanel(contentRect: CGRect(origin: .zero, size: size),
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = true
        panel.contentView = NSHostingView(rootView: MeetingWidgetView(
            onOpen: { [weak self] in self?.onOpen() },
            onEnd: { [weak self] in self?.onEnd() }
        ))
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(CGPoint(x: screen.maxX - size.width - 6, y: screen.midY - size.height / 2))
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
        self.panel = panel
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}

/// Lets clicks land on the widget's buttons without bringing Ellie forward.
private final class DraggablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

struct MeetingWidgetView: View {
    let onOpen: () -> Void
    let onEnd: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 12) {
            Button(action: onOpen) {
                VStack(spacing: 12) {
                    Image(nsImage: MenuBarIcon.recording)
                        .renderingMode(.template)
                        .foregroundStyle(Color.paper)
                    MeetingLevelBars()
                }
                .frame(width: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open your notes")

            if hovering {
                Button(action: onEnd) {
                    DoodleIcon(.stop, size: 14)
                        .foregroundStyle(Color.liveInk)
                        .frame(width: 26, height: 26)
                        .background(Color.live, in: Circle())
                }
                .buttonStyle(.plain)
                .help("End meeting")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.vertical, 16)
        .frame(width: 48)
        .background(Color.liveInk, in: Capsule())   // stays dark in dark mode, so the lime reads
        .overlay(Capsule().strokeBorder(Color.paper.opacity(0.12)))
        .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
        .animation(.easeOut(duration: 0.15), value: hovering)
        .onHover { hovering = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Three short bars that move with the mic, like a quieter version of the pill.
private struct MeetingLevelBars: View {
    var body: some View {
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let level = CGFloat(MicLevel.shared.value)
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { index in
                    let wobble = 0.6 + 0.4 * sin(time * (5 + Double(index) * 1.7) + Double(index))
                    Capsule()
                        .fill(Color.live)
                        .frame(width: 3, height: 4 + 12 * max(level, 0.15) * wobble)
                }
            }
            .frame(height: 18)
        }
    }
}
