#if DEBUG
import AppKit
import SwiftUI

/// A developer tool, only in Debug builds: renders Ellie's screens to PNG
/// files and quits, so design changes can be checked without clicking
/// around. Run the Debug app with `-ellieSnapshots /some/folder`.
enum Snapshots {
    /// Called first thing at launch. Returns false if no snapshot was asked for.
    @MainActor
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "-ellieSnapshots"), index + 1 < args.count else { return false }
        let folder = URL(fileURLWithPath: args[index + 1])
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        for (name, view) in screens {
            for scheme in [ColorScheme.light, .dark] {
                let suffix = scheme == .light ? "light" : "dark"
                save(view, scheme: scheme, to: folder.appendingPathComponent("\(name)-\(suffix).png"))
            }
        }
        return true
    }

    /// Every screen to render, with a name for its file.
    @MainActor
    private static var screens: [(String, AnyView)] {
        [
            ("style-guide", AnyView(StyleGuideContent().frame(width: 680))),
            ("icons", AnyView(iconSheet)),
            ("home", AnyView(window(HomeContent(meetings: sampleMeetings, activeID: "live", searchText: .constant(""))))),
            ("home-empty", AnyView(window(HomeContent(meetings: [], activeID: nil, searchText: .constant(""))))),
            ("meeting-recording", AnyView(window(meetingPage(recording)))),
            ("meeting-notes", AnyView(window(meetingPage(finished)))),
            ("meeting-transcript", AnyView(window(meetingPage(withTranscript, tab: .transcript)))),
            ("meeting-generate", AnyView(window(meetingPage(withTranscript, tab: .summary)))),
            ("capsules", AnyView(capsuleSheet)),
            ("small-moments", AnyView(smallMoments)),
            ("onboarding", AnyView(onboardingSheet)),
            ("settings", AnyView(settingsSheet)),
            ("menubar-big", AnyView(HStack(spacing: 30) {
                ForEach(Array([MenuBarIcon.idle, MenuBarIcon.listening, MenuBarIcon.thinking].enumerated()), id: \.offset) { _, icon in
                    Image(nsImage: icon).renderingMode(.template).resizable().scaledToFit().frame(height: 120).foregroundStyle(Color.ink)
                }
            }.padding(30))),
        ]
    }

    /// A 1040x720 window, like the design references.
    @MainActor
    private static func window(_ content: some View) -> some View {
        content.frame(width: 1040, height: 720, alignment: .top).clipped()
    }

    @MainActor
    private static func meetingPage(_ meeting: Meeting, tab: MeetingTab? = nil) -> some View {
        MeetingPage(meeting: meeting, isActive: meeting.endedAt == nil, isWriting: false, partials: [:],
                    title: .constant(meeting.title), myNotes: .constant(meeting.myNotes),
                    aiNotes: .constant(meeting.aiNotes), startTab: tab)
            .environment(\.staticText, true)
    }

    private static var recording: Meeting {
        let start = Calendar.current.date(bySettingHour: 16, minute: 0, second: 0, of: .now)!
        var m = Meeting(id: "r", title: "Weekly design crit", startedAt: start)
        m.myNotes = "pill: dark or light?? M thinks dark reads better on wallpapers\nempty state needs the elephant, not just text\nask about menu bar size, 16px enough?"
        return m
    }

    private static var withTranscript: Meeting {
        var m = recording
        m.endedAt = m.startedAt.addingTimeInterval(32 * 60)
        m.transcript = [
            TranscriptLine(time: 4, speaker: "You", text: "Okay, let's start with the pill. I'm torn between dark and light."),
            TranscriptLine(time: 12, speaker: "Them", text: "I think the dark one reads better on light wallpapers, honestly."),
            TranscriptLine(time: 21, speaker: "You", text: "Agreed. And the empty state should have the elephant, not just text."),
        ]
        return m
    }

    private static var finished: Meeting {
        var m = recording
        m.endedAt = m.startedAt.addingTimeInterval(32 * 60)
        m.myNotes = "dictation pill stays dark, reads better on light wallpapers\nempty states get the elephant never text alone\nis 16 px enough for the menu bar face or 18"
        m.aiNotes = """
        ## Decisions
        - The dictation pill stays dark; it reads better on light wallpapers.
        - Empty states get the elephant, never text alone.

        ## Open questions
        - Is 16 px enough for the menu bar face, or should it be 18?
        - Should lime ever appear in dark mode beyond the recording state?

        ## Next steps
        - Manav shares wallpaper screenshots for the pill test.
        - Redraw the onboarding screens in the new style by Monday.
        """
        return m
    }

    /// Onboarding pages, using its real pieces (the window itself needs the live app).
    @MainActor
    private static var onboardingSheet: some View {
        VStack(alignment: .leading, spacing: 40) {
            ProgressDots(current: 0, total: 9)
            StepText(title: .marker("An elephant ", "never", " forgets.", size: 38, tracking: -1.8),
                     message: "Ellie types what you say, anywhere on your Mac, and remembers your meetings for you. Everything stays on this Mac. Setup takes about two minutes.",
                     showsElephant: true)
            StepText(title: .marker("Then, the ", "other side", " of calls.", size: 38, tracking: -1.8),
                     message: "For meeting notes, Ellie listens to what your Mac plays, like the people on a Zoom or Meet call.") {
                StatusLine(done: true, text: "Asked. If macOS showed a prompt, click Allow.")
                CommandBox(command: "curl -fsSL https://claude.ai/install.sh | bash")
                StatusLine(done: false, text: "Claude Code needs you to log in")
            }
        }
        .padding(44)
        .frame(width: 640, alignment: .leading)
    }

    /// Settings cards, using its real pieces.
    @MainActor
    private static var settingsSheet: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text("Settings").font(EllieFonts.halant(38)).tracking(-1.4).foregroundStyle(Color.ink)
            SettingsSection("Dictation") {
                SettingsRow("Dictation key", detail: "Hold it, speak, let go.") {
                    Text("Right Option").textStyle(.body).foregroundStyle(Color.muted)
                }
                SettingsDivider()
                SettingsRow("Split into messages", detail: "In WhatsApp, Messages, Slack and other chat apps, send one dictation as several messages.") {
                    Toggle("", isOn: .constant(true)).labelsHidden().toggleStyle(.switch)
                }
            }
            SettingsSection("Meetings") {
                SettingsRow("Notes template", detail: "The shape every meeting's notes follow.") {
                    Button("Edit") {}.buttonStyle(.ellieSecondary)
                }
            }
            HStack(spacing: 14) {
                DoodleIcon(.close, size: 14)
                DoodleIcon(.close, size: 24)
            }
            .foregroundStyle(Color.ink)
        }
        .padding(32)
        .frame(width: 640, alignment: .leading)
    }

    /// The pill, the call prompt, the menu bar icons and the app icon.
    @MainActor
    private static var smallMoments: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 16) {
                PillView(state: .listening, previewLevel: 0.75).fixedSize()
                PillView(state: .transcribing).fixedSize()
            }
            CallPromptView(title: "Zoom is using your mic.", message: "Take notes for this call?",
                           primary: "Take notes", onPrimary: {}, onDismiss: {})
                .background(Color.elephantBlue.opacity(0.35), in: RoundedRectangle(cornerRadius: 22))
            CallPromptView(title: "Weekly design crit", message: "4:00 PM \u{2013} 4:30 PM",
                           primary: "Join & take notes", onPrimary: {}, onDismiss: {})
            HStack(spacing: 20) {
                ForEach(Array([MenuBarIcon.idle, MenuBarIcon.listening, MenuBarIcon.thinking].enumerated()), id: \.offset) { _, icon in
                    Image(nsImage: icon).renderingMode(.template).foregroundStyle(Color.ink)
                }
                Text("Thu 4:02 PM").font(EllieFonts.geist(13, weight: 500)).foregroundStyle(Color.ink)
            }
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
            HStack(spacing: 16) {
                ForEach([128, 32, 16], id: \.self) { size in
                    Image(nsImage: NSImage(named: "AppIcon") ?? NSImage())
                        .resizable().frame(width: CGFloat(size), height: CGFloat(size))
                }
            }
        }
        .padding(32)
    }

    /// The floating capsules in each state.
    @MainActor
    private static var capsuleSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                FloatingCapsule {
                    VoiceBars(heights: [8, 13, 17, 11, 18, 14, 9])
                    Text("Transcribing")
                }
                FloatingCapsule(kind: .outline) {
                    DoodleIcon(.stop, size: 14)
                    Text("End")
                }
            }
            HStack(spacing: 10) {
                FloatingCapsule {
                    DoodleIcon(.sparkle, size: 16).foregroundStyle(Color.live)
                    Text("Enhancing notes")
                }
                FloatingCapsule(kind: .live) {
                    DoodleIcon(.tick, size: 16)
                    Text("Notes written")
                }
            }
        }
        .padding(32)
    }

    /// Meetings that match the design mockups.
    private static var sampleMeetings: [Meeting] {
        let calendar = Calendar.current
        func at(_ hour: Int, _ minute: Int, daysAgo: Int = 0) -> Date {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: .now)!
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
        }
        func meeting(_ id: String, _ title: String, _ start: Date, _ notes: String) -> Meeting {
            var m = Meeting(id: id, title: title, startedAt: start, endedAt: start.addingTimeInterval(1800))
            m.myNotes = notes
            return m
        }
        var live = Meeting(id: "live", title: "Weekly design crit", startedAt: .now.addingTimeInterval(-724))
        live.myNotes = "pill: dark or light?? M thinks dark reads better on wallpapers"
        return [
            live,
            meeting("a", "Onboarding copy jam", at(14, 30), "\u{201C}\u{2026}keep the welcome to one line, the elephant does the rest\u{201D}"),
            meeting("b", "Call with the printer", at(11, 0), "Proofs by Tuesday, matte stock, 200 copies"),
            meeting("c", "Portfolio review", at(18, 15, daysAgo: 1), "Lead with the Aurora case study, cut the process slides"),
            meeting("d", "Pricing chat", at(10, 40, daysAgo: 1), "Two tiers felt cleaner than three"),
        ]
    }

    /// Every doodle at two sizes, plus the places they appear.
    @MainActor
    private static var iconSheet: some View {
        let all: [Doodle] = [.back, .calendar, .clock, .more, .search, .sparkle, .stop, .template, .tick, .transcript]
        return VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 18) { ForEach(all, id: \.self) { DoodleIcon($0, size: 16) } }
            HStack(spacing: 18) { ForEach(all, id: \.self) { DoodleIcon($0, size: 28) } }
            HStack(spacing: 8) {
                MetaChip(icon: .calendar, text: "Today, 4:00 PM")
                MetaChip(icon: .clock, text: "32 min")
                MetaChip(icon: nil, text: "Recording 12:04", live: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                StatusLine(done: true, text: "Microphone allowed")
                StatusLine(done: false, text: "Accessibility not yet")
            }
            MarkdownView(markdown: "- [x] Send the proofs\n- [ ] Book the printer", authorship: nil)
        }
        .foregroundStyle(Color.ink)
        .padding(32)
        .frame(width: 560, alignment: .leading)
    }

    @MainActor
    private static func save(_ view: AnyView, scheme: ColorScheme, to url: URL) {
        let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        appearance?.performAsCurrentDrawingAppearance {
            let renderer = ImageRenderer(content: view
                .background(Color.canvas)
                .environment(\.colorScheme, scheme))
            renderer.scale = 2
            guard let image = renderer.nsImage,
                  let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
            else { return }
            try? png.write(to: url)
        }
    }
}
#endif
