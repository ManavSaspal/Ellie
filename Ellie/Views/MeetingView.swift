import AppKit
import SwiftUI

/// One meeting. Connects the page to the meeting store: reads the meeting,
/// saves edits, and runs actions like ending the meeting or writing notes.
/// The page itself (what you see) is `MeetingPage`, below.
struct MeetingView: View {
    let meetingID: String
    @Environment(MeetingStore.self) private var store

    var body: some View {
        if let meeting = store.meeting(meetingID) {
            let isActive = store.activeID == meetingID
            MeetingPage(
                meeting: meeting,
                isActive: isActive,
                isWriting: store.writingNotes.contains(meetingID),
                partials: isActive ? store.recorder.partials : [:],
                notices: notices(isActive: isActive),
                notesProblem: store.notesProblems[meetingID],
                title: binding(\.title),
                myNotes: binding(\.myNotes),
                aiNotes: binding(\.aiNotes),
                onHome: { store.selectedID = nil },
                onEnd: { store.endMeeting() },
                onWriteNotes: { Task { await store.writeNotes(for: meetingID) } },
                onShowInFinder: {
                    NSWorkspace.shared.activateFileViewerSelecting([store.folder.appendingPathComponent(meetingID)])
                },
                onTrash: { store.moveToTrash(meetingID) }
            )
        }
    }

    /// Problems worth telling you about at the top of the page.
    private func notices(isActive: Bool) -> [String] {
        var list: [String] = []
        if isActive, let callProblem = store.recorder.callAudioProblem {
            list.append("Only your mic is being transcribed. \(callProblem)")
        }
        if let problem = store.problem { list.append(problem) }
        return list
    }

    /// Lets a text field edit one property of this meeting in the store.
    private func binding(_ keyPath: WritableKeyPath<Meeting, String>) -> Binding<String> {
        Binding(
            get: { store.meeting(meetingID)?[keyPath: keyPath] ?? "" },
            set: { newValue in store.update(meetingID) { $0[keyPath: keyPath] = newValue } }
        )
    }

    /// "Today, 2:30 PM", "Yesterday, 9:00 AM" or "Nov 18, 4:15 PM".
    static func when(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today, \(time)" }
        if calendar.isDateInYesterday(date) { return "Yesterday, \(time)" }
        return date.formatted(.dateTime.month(.abbreviated).day()) + ", \(time)"
    }

    /// "4:07" or "1:02:45".
    static func elapsed(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// The meeting page, Granola style: a back button, a big title, chips, then
/// three tabs. My notes is your notepad, Transcript is everything said, and
/// Summary is the notes Ellie writes. Floating capsules sit at the bottom
/// while recording and while notes are being written.
///
/// It only draws; every change goes back through the bindings and actions,
/// so it can be previewed (and saved as an image) with sample meetings.
struct MeetingPage: View {
    let meeting: Meeting
    let isActive: Bool
    let isWriting: Bool
    let partials: [String: String]
    var notices: [String] = []
    var notesProblem: String? = nil
    @Binding var title: String
    @Binding var myNotes: String
    @Binding var aiNotes: String
    var onHome: () -> Void = {}
    var onEnd: () -> Void = {}
    var onWriteNotes: () -> Void = {}
    var onShowInFinder: () -> Void = {}
    var onTrash: () -> Void = {}
    /// Opens on this tab instead of the usual one (for previews).
    var startTab: MeetingTab? = nil

    /// The tab you picked. Until you pick one, it follows the meeting:
    /// My notes while recording, Summary once notes are written.
    @State private var chosenTab: MeetingTab?
    @State private var editingAINotes = false
    @State private var notesJustWritten = false
    @Environment(\.staticText) private var staticText

    private var tab: MeetingTab {
        chosenTab ?? startTab ?? (!isActive && !meeting.aiNotes.isEmpty ? .summary : .notes)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                header
                MeetingTabBar(selection: Binding(get: { tab }, set: { chosenTab = $0 }),
                              transcriptIsLive: isActive)
                    .padding(.bottom, 26)
                content
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(.horizontal, 48)
            .padding(.top, 56)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            floatingControls
                .padding(.bottom, 30)
        }
        .background(Color.canvas)
        .animation(.spring(duration: 0.35), value: isWriting)
        .animation(.easeOut(duration: 0.4), value: notesJustWritten)
        .onChange(of: meeting.aiNotes) { old, new in
            // Fresh notes arrived: show them, like flipping to "Enhanced" before.
            if old.isEmpty && !new.isEmpty { chosenTab = .summary }
        }
        .onChange(of: isWriting) { wasWriting, writing in
            guard wasWriting, !writing, notesProblem == nil, !meeting.aiNotes.isEmpty else { return }
            notesJustWritten = true
            Task {
                try? await Task.sleep(for: .seconds(3))
                notesJustWritten = false
            }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onHome) {
                HStack(spacing: 4) {
                    DoodleIcon(.back, size: 14)
                    Text("Home")
                }
                .font(EllieFonts.geist(12.5, weight: 500))
                .foregroundStyle(Color.ink)
                .padding(.leading, 8)
                .padding(.trailing, 12)
                .frame(height: 30)
                .background(Color.surface, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("[", modifiers: .command)
            .padding(.bottom, 16)

            Group {
                if staticText {
                    Text(title.isEmpty ? "New meeting" : title)
                } else {
                    TextField("New meeting", text: $title)
                        .textFieldStyle(.plain)
                }
            }
            .textStyle(.title)
            .foregroundStyle(Color.ink)
            .padding(.bottom, 5)

            HStack(spacing: 8) {
                MetaChip(icon: .calendar, text: MeetingView.when(meeting.startedAt))
                if isActive {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        MetaChip(icon: nil,
                                 text: "Recording " + MeetingView.elapsed(from: meeting.startedAt, to: context.date),
                                 live: true)
                    }
                } else if let end = meeting.endedAt {
                    MetaChip(icon: .clock, text: "\(max(1, Int(end.timeIntervalSince(meeting.startedAt) / 60))) min")
                }
                Spacer()
                moreMenu
            }

            ForEach(notices, id: \.self) { notice in
                errorText(notice).padding(.top, 10)
            }
        }
        .padding(.bottom, 18)
    }

    private var moreMenu: some View {
        Menu {
            if !meeting.aiNotes.isEmpty {
                Button(editingAINotes ? "Done Editing" : "Edit Notes") {
                    chosenTab = .summary
                    editingAINotes.toggle()
                }
                Button("Copy Notes") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(meeting.aiNotes, forType: .string)
                }
                Button("Rewrite Notes", action: onWriteNotes)
                    .disabled(isActive || isWriting)
                Divider()
            }
            Button("Show in Finder", action: onShowInFinder)
            Button("Move to Trash", role: .destructive, action: onTrash)
        } label: {
            DoodleIcon(.more, size: 18)
                .foregroundStyle(Color.muted)
                .frame(width: 32, height: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    /// Problems are shown in Ink, medium weight. Never lime: lime means live.
    private func errorText(_ text: String) -> some View {
        Text(text)
            .textStyle(.caption)
            .foregroundStyle(Color.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Tabs

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .notes:
            notesEditor(text: $myNotes, placeholder: "Write notes\u{2026}")
        case .transcript:
            TranscriptList(lines: meeting.transcript, partials: partials)
        case .summary:
            summary
        }
    }

    @ViewBuilder
    private var summary: some View {
        if !meeting.aiNotes.isEmpty && editingAINotes {
            notesEditor(text: $aiNotes, placeholder: "")
        } else if !meeting.aiNotes.isEmpty && staticText {
            MarkdownView(markdown: meeting.aiNotes, authorship: NoteAuthorship(myNotes: meeting.myNotes))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else if !meeting.aiNotes.isEmpty {
            ScrollView {
                MarkdownView(markdown: meeting.aiNotes, authorship: NoteAuthorship(myNotes: meeting.myNotes))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 100)   // room above the floating capsules
            }
            .scrollIndicators(.never)
        } else {
            summaryPlaceholder
        }
    }

    /// Summary before any notes exist: why it's empty, and the button to
    /// write them once the meeting is over.
    private var summaryPlaceholder: some View {
        let hasMaterial = !meeting.transcript.isEmpty || !meeting.myNotes.isEmpty
        let message = if isWriting {
            "Ellie is writing your notes from the transcript and what you wrote."
        } else if isActive {
            "When the meeting ends, Ellie can turn the transcript and your notes into a summary."
        } else if hasMaterial {
            "Turn the transcript and your notes into a summary."
        } else {
            "Nothing to summarize. This meeting has no transcript or notes."
        }
        return VStack(alignment: .leading, spacing: 16) {
            Text(message)
                .textStyle(.body)
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
            if !isActive && !isWriting && hasMaterial {
                Button(action: onWriteNotes) {
                    HStack(spacing: 8) {
                        DoodleIcon(.sparkle, size: 15).foregroundStyle(Color.live)
                        Text(notesProblem == nil ? "Generate notes" : "Try again")
                    }
                    .font(EllieFonts.geist(13.5, weight: 500))
                    .foregroundStyle(Color.paper)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(Color.liveInk, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                if let notesProblem { errorText(notesProblem) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func notesEditor(text: Binding<String>, placeholder: String) -> some View {
        if staticText {
            Text(text.wrappedValue.isEmpty ? placeholder : text.wrappedValue)
                .font(EllieFonts.geist(15))
                .lineSpacing(9)
                .foregroundStyle(text.wrappedValue.isEmpty ? Color.muted : Color.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            TextEditor(text: text)
                .font(EllieFonts.geist(15))
                .lineSpacing(9)
                .foregroundStyle(Color.ink)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
                .contentMargins(.bottom, 100, for: .scrollContent)
                .padding(.leading, -5)   // line the text up with the title
                .overlay(alignment: .topLeading) {
                    if text.wrappedValue.isEmpty {
                        Text(placeholder)
                            .font(EllieFonts.geist(15))
                            .foregroundStyle(Color.muted)
                            .allowsHitTesting(false)
                    }
                }
        }
    }

    // MARK: Floating controls

    /// While recording: Transcribing (opens the Transcript tab) and End.
    /// While writing notes: Enhancing notes, then Notes written for 3 seconds.
    /// After the meeting: nothing.
    @ViewBuilder
    private var floatingControls: some View {
        HStack(spacing: 10) {
            if isActive {
                Button { chosenTab = .transcript } label: {
                    FloatingCapsule {
                        VoiceBars(heights: [8, 13, 17, 11, 18, 14, 9])
                        Text("Transcribing")
                    }
                }
                .buttonStyle(.plain)
                .help("Show the transcript")

                Button(action: onEnd) {
                    FloatingCapsule(kind: .outline) {
                        DoodleIcon(.stop, size: 14)
                        Text("End")
                    }
                }
                .buttonStyle(.plain)
            } else if isWriting {
                FloatingCapsule {
                    DoodleIcon(.sparkle, size: 16).foregroundStyle(Color.live)
                    Text("Enhancing notes")
                }
                .transition(.opacity)
            } else if notesJustWritten {
                FloatingCapsule(kind: .live) {
                    DoodleIcon(.tick, size: 16)
                    Text("Notes written")
                }
                .transition(.opacity)
            }
        }
    }
}
