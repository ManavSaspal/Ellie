import AppKit
import Observation
import SwiftUI

/// Ellie's meeting companion, Granola style. Every second it checks:
/// - a calendar event is starting: card "Team stand up, Join & take notes"
/// - a call app started using the mic: card "Zoom is using your mic. Take notes?"
/// - the call ended during a meeting: card "Call ended? End meeting"
/// - a meeting is recording: the floating widget on the right edge
///
/// The cards can be turned off in Settings ("Offer to take notes on calls").
@Observable
final class CallWatcher {
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "offerNotesOnCalls") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "offerNotesOnCalls") }
    }

    private let detector = CallDetector()
    private let meetings: MeetingStore
    @ObservationIgnored private let card = CallPromptCard()
    @ObservationIgnored private let widget = MeetingWidget()
    @ObservationIgnored private var watch: Task<Void, Never>?
    /// The call we already asked about, so we only ask once per call.
    @ObservationIgnored private var askedForCall = false
    /// Calendar events already offered, so each one is offered once.
    @ObservationIgnored private var offeredEvents: Set<String> = []
    /// When we last offered a calendar event. Its call starting right after
    /// shouldn't trigger a second card.
    @ObservationIgnored private var lastCalendarOffer: Date?
    /// Whether a call app was seen during the current meeting. Only then does
    /// "Call ended?" make sense (not for an in-person meeting).
    @ObservationIgnored private var sawCallDuringMeeting = false
    /// Set when the call app let go of the mic during a meeting.
    @ObservationIgnored private var callEndedAt: Date?

    /// Opens the main window. Set by the menu bar label, which can open windows.
    @ObservationIgnored var openMainWindow: () -> Void = {}

    init(meetings: MeetingStore) {
        self.meetings = meetings
        widget.onOpen = { [weak self] in
            guard let self else { return }
            self.meetings.selectedID = self.meetings.activeID
            self.openMainWindow()
        }
        widget.onEnd = { [weak self] in self?.meetings.endMeeting() }
    }

    func start() {
        guard watch == nil else { return }
        detector.start()
        watch = Task { [weak self] in
            while !Task.isCancelled {
                self?.check()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func check() {
        let inMeeting = meetings.activeID != nil
        updateWidget(inMeeting: inMeeting)
        if !inMeeting { sawCallDuringMeeting = false }

        guard Self.isEnabled else { card.hide(); return }
        if !inMeeting { offerCalendarEvent() }

        let app = detector.callApp
        if let app {
            callEndedAt = nil
            if inMeeting { sawCallDuringMeeting = true }
            let justOfferedCalendar = lastCalendarOffer.map { Date().timeIntervalSince($0) < 10 * 60 } ?? false
            if !inMeeting && !askedForCall && !justOfferedCalendar {
                askedForCall = true
                card.show(
                    title: "\(app) is using your mic.",
                    message: "Take notes for this call?",
                    primary: "Take notes",
                    onPrimary: { [weak self] in
                        self?.meetings.startMeeting()
                        self?.openMainWindow()
                    }
                )
            }
            if inMeeting { card.hideIfAsking(about: .start) }
        } else {
            askedForCall = false
            card.hideIfAsking(about: .start)
            // The call stopped during a meeting: after a short wait (people
            // rejoin, switch devices), offer to end it.
            if inMeeting && sawCallDuringMeeting {
                if callEndedAt == nil { callEndedAt = Date() }
                if let ended = callEndedAt, Date().timeIntervalSince(ended) > 15, !card.isShowing {
                    card.show(
                        title: "Call ended?",
                        message: "Nothing's using your mic anymore.",
                        primary: "End meeting",
                        kind: .end,
                        onPrimary: { [weak self] in
                            self?.meetings.endMeeting()
                            self?.openMainWindow()
                        }
                    )
                }
            } else if !inMeeting {
                callEndedAt = nil
                card.hideIfAsking(about: .end)
            }
        }
        if inMeeting { card.hideIfAsking(about: .calendar) }
    }

    /// "Team stand up · 10:00 – 10:30 · Join & take notes", once per event,
    /// from a minute before it starts until two minutes after.
    private func offerCalendarEvent() {
        guard let event = CalendarNamer.startingEvent(), !offeredEvents.contains(event.id) else { return }
        offeredEvents.insert(event.id)
        lastCalendarOffer = Date()
        let times = "\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))"
        card.show(
            title: event.title,
            message: times,
            primary: event.joinURL == nil ? "Take notes" : "Join & take notes",
            kind: .calendar,
            onPrimary: { [weak self] in
                if let url = event.joinURL { NSWorkspace.shared.open(url) }
                self?.meetings.startMeeting()
                self?.openMainWindow()
            }
        )
    }

    /// The widget shows while a meeting records, except when Ellie itself is
    /// in front (you're already looking at your notes).
    private func updateWidget(inMeeting: Bool) {
        if inMeeting && !NSApp.isActive {
            widget.show()
        } else {
            widget.hide()
        }
    }
}

/// The floating card itself: a small panel that never steals focus from
/// your call, and fades away by itself after a while.
final class CallPromptCard {
    enum Kind { case start, end, calendar }

    private(set) var isShowing = false
    private var kind: Kind = .start
    private var panel: NSPanel?
    private var autoHide: Task<Void, Never>?

    func show(title: String, message: String, primary: String, kind: Kind = .start, onPrimary: @escaping () -> Void) {
        hide()
        self.kind = kind
        let view = CallPromptView(
            title: title, message: message, primary: primary,
            onPrimary: { [weak self] in onPrimary(); self?.hide() },
            onDismiss: { [weak self] in self?.hide() }
        )
        let hosting = NSHostingView(rootView: view)
        let size = hosting.fittingSize   // as big as the card needs, plus room for its shadow
        let panel = KeyablePanel(contentRect: CGRect(origin: .zero, size: size),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.contentView = hosting
        if let screen = NSScreen.main?.visibleFrame {
            // At your Ellie spot, with the pill and the meeting widget. The view
            // has 20pt of shadow room at the sides, so tuck that past the edge.
            // Above (or, on the side edges, beside) where the dictation pill shows, so the two never overlap.
            let spot = FloatingSpot.saved
            let pillRoom: CGFloat = spot.isSide ? 80 + size.height / 2 : 44
            var origin = spot.origin(for: size, on: screen, stacked: pillRoom)
            switch spot {
            case .left: origin.x -= 14
            case .right: origin.x += 14
            case .bottom: break
            }
            panel.setFrameOrigin(origin)
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
        self.panel = panel
        isShowing = true

        autoHide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(45))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func hideIfAsking(about kind: Kind) {
        if isShowing && self.kind == kind { hide() }
    }

    func hide() {
        autoHide?.cancel()
        panel?.orderOut(nil)
        panel = nil
        isShowing = false
    }
}

/// A panel that can take clicks on its buttons without bringing Ellie to
/// the front (so your call app stays in front).
private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

struct CallPromptView: View {
    let title: String
    let message: String
    let primary: String
    let onPrimary: () -> Void
    let onDismiss: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            ElephantFace(width: 60)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(EllieFonts.geist(15, weight: 500))
                    .foregroundStyle(Color.ink)
                    .lineLimit(2)
                Text(message)
                    .textStyle(.snippet)
                    .foregroundStyle(Color.muted)
                HStack(spacing: 8) {
                    Button("Not now", action: onDismiss)
                        .buttonStyle(EllieButtonStyle(kind: .secondary, small: true))
                    Button(primary, action: onPrimary)
                        .buttonStyle(EllieButtonStyle(kind: .primary, small: true))
                }
                .padding(.top, 10)
            }
            .frame(width: 230, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 22))
        // A clear way out, same as "Not now".
        .overlay(alignment: .topTrailing) {
            Button(action: onDismiss) {
                DoodleIcon(.close, size: 12)
                    .foregroundStyle(Color.muted)
                    .frame(width: 24, height: 24)
                    .background(Color.ink.opacity(0.06), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close")
            .padding(8)
        }
        // The shadow goes on the card's shape only, so text and buttons inside stay crisp.
        .background(
            RoundedRectangle(cornerRadius: EllieRadius.card, style: .continuous)
                .fill(Color.canvas)
                .shadow(color: Color.liveInk.opacity(0.12), radius: 15, y: 10)
        )
        // In dark mode a shadow barely shows, so the card gets a hairline edge.
        .overlay {
            if colorScheme == .dark {
                RoundedRectangle(cornerRadius: EllieRadius.card, style: .continuous).strokeBorder(Color.hairline)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 30)   // room for the shadow below the card
    }
}

#Preview {
    CallPromptView(title: "Zoom is using your mic.", message: "Take notes for this call?",
                   primary: "Take notes", onPrimary: {}, onDismiss: {})
        .background(Color.elephantBlue.opacity(0.4))
}
