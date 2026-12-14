import AppKit
import SwiftUI

/// A small floating capsule while a meeting records, Granola style: Ellie's
/// mark and bars that move with the voices. Click it to open your notes;
/// hover to reveal a stop button. It sits at your Ellie spot, with the
/// dictation pill: flat at the bottom, upright on the left or right edge.
/// It hides while Ellie's own window is in front.
final class MeetingWidget {
    private var panel: NSPanel?
    private var spotObserver: NSObjectProtocol?
    var onOpen: () -> Void = {}
    var onEnd: () -> Void = {}

    var isShowing: Bool { panel != nil }

    /// True while any meeting widget is up, so the dictation pill makes room.
    private(set) static var isOnScreen = false

    /// Its size at a spot, shadow room included.
    static func size(at spot: FloatingSpot) -> CGSize {
        spot.isSide ? CGSize(width: 64, height: 168) : CGSize(width: 168, height: 64)
    }

    func show() {
        guard panel == nil else { return }
        let spot = FloatingSpot.saved
        let size = Self.size(at: spot)
        let panel = DraggablePanel(contentRect: CGRect(origin: .zero, size: size),
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.contentView = NSHostingView(rootView: view(at: spot))
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(spot.origin(for: size, on: screen))
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
        self.panel = panel
        Self.isOnScreen = true
        // Follow the pill when you drag it to another spot.
        spotObserver = NotificationCenter.default.addObserver(forName: FloatingSpot.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.moveToSpot() }
        }
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
        Self.isOnScreen = false
        if let spotObserver { NotificationCenter.default.removeObserver(spotObserver) }
        spotObserver = nil
    }

    private func view(at spot: FloatingSpot) -> MeetingWidgetView {
        MeetingWidgetView(horizontal: !spot.isSide,
                          onOpen: { [weak self] in self?.onOpen() },
                          onEnd: { [weak self] in self?.onEnd() })
    }

    private func moveToSpot() {
        guard let panel, let screen = NSScreen.main?.visibleFrame else { return }
        let spot = FloatingSpot.saved
        let size = Self.size(at: spot)
        panel.contentView = NSHostingView(rootView: view(at: spot))
        panel.setFrame(CGRect(origin: spot.origin(for: size, on: screen), size: size), display: true)
    }
}

/// Lets clicks land on the widget's buttons without bringing Ellie forward.
private final class DraggablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

struct MeetingWidgetView: View {
    /// Lying flat, for the bottom of the screen. Upright on the side edges.
    var horizontal = false
    let onOpen: () -> Void
    let onEnd: () -> Void
    @State private var hovering = false

    private var layout: AnyLayout {
        horizontal ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 12))
    }

    var body: some View {
        layout {
            Button(action: onOpen) {
                layout {
                    Image(nsImage: MenuBarIcon.recording)
                        .renderingMode(.template)
                        .foregroundStyle(Color.paper)
                    MeetingLevelBars()
                }
                .frame(width: horizontal ? nil : 44, height: horizontal ? 44 : nil)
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
        .padding(horizontal ? .horizontal : .vertical, 16)
        .frame(width: horizontal ? nil : 48, height: horizontal ? 48 : nil)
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
