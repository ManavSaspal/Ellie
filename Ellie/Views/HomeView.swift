import SwiftUI

/// The first page of Ellie's window, Granola style: a calm list of meetings
/// grouped by day, with search and a Start meeting button at the top.
struct HomeView: View {
    @Environment(MeetingStore.self) private var store
    @Binding var editingTemplate: Bool
    @Binding var showingSettings: Bool
    @State private var searchText = ""

    var body: some View {
        ScrollView {
            HomeContent(
                meetings: store.meetings,
                activeID: store.activeID,
                searchText: $searchText,
                onOpen: { store.selectedID = $0 },
                onStart: { store.startMeeting() },
                onTrash: { store.moveToTrash($0) },
                onTemplate: { editingTemplate = true },
                onSettings: { showingSettings = true }
            )
            // Recent dictations, below the meetings.
            DictationHistorySection()
                .frame(maxWidth: 720, alignment: .leading)
                .padding(.horizontal, 48)
                .padding(.bottom, 48)
                .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
        .background(Color.canvas)
    }
}

/// The Home page itself, separate from the store so it can be previewed
/// (and saved as an image) with sample meetings.
struct HomeContent: View {
    let meetings: [Meeting]
    let activeID: String?
    @Binding var searchText: String
    var onOpen: (String) -> Void = { _ in }
    var onStart: () -> Void = {}
    var onTrash: (String) -> Void = { _ in }
    var onTemplate: () -> Void = {}
    var onSettings: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topBar
                .padding(.bottom, 28)

            // Spacing is tighter than the mockup's numbers because Instrument
            // Serif's line box is taller than CSS's line-height: 1.
            Text.marker("Good ", Self.partOfDay(), ".", size: 46)
                .markerHighlight()
                .padding(.bottom, 18)

            let active = activeID.flatMap { id in meetings.first { $0.id == id } }
            if let active {
                liveCard(active)
                    .padding(.bottom, 30)
            }

            if meetings.isEmpty {
                emptyState
            } else {
                // While a meeting is live it has its own card, so the list
                // only shows it again when you search.
                let listed = searchText.isEmpty ? meetings.filter { $0.id != activeID } : meetings
                let matches = MeetingSearch.search(searchText, in: listed)
                if matches.isEmpty && !searchText.isEmpty {
                    Text("No meetings mention \u{201C}\(searchText)\u{201D}.")
                        .textStyle(.body)
                        .foregroundStyle(Color.muted)
                        .padding(.leading, 14)
                } else {
                    ForEach(Self.groups(matches), id: \.title) { group in
                        section(group)
                    }
                }
            }
        }
        .frame(maxWidth: 720, alignment: .leading)
        .padding(.horizontal, 48)
        .padding(.top, 56)       // clear of the window's traffic-light buttons
        .padding(.bottom, 48)
        .frame(maxWidth: .infinity)
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 9) {
                DoodleIcon(.search, size: 15)
                    .foregroundStyle(Color.muted)
                TextField("Search notes and transcripts", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(EllieFonts.geist(13.5))
                    .foregroundStyle(Color.ink)
            }
            .padding(.horizontal, 16)
            .frame(height: 38)
            .background(Color.surface, in: Capsule())

            Button(action: onTemplate) {
                DoodleIcon(.template, size: 16)
                    .foregroundStyle(Color.ink)
                    .frame(width: 38, height: 38)
                    .background(Color.surface, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Notes template")

            Button(action: onSettings) {
                DoodleIcon(.settings, size: 16)
                    .foregroundStyle(Color.ink)
                    .frame(width: 38, height: 38)
                    .background(Color.surface, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Settings")

            if activeID == nil {
                Button(action: onStart) {
                    HStack(spacing: 8) {
                        Circle().fill(Color.live).frame(width: 8, height: 8)
                        Text("Start meeting")
                    }
                }
                .buttonStyle(.ellie)
            }
        }
    }

    // MARK: Live meeting

    /// The meeting happening right now: a lime card you can't miss.
    private func liveCard(_ meeting: Meeting) -> some View {
        Button { onOpen(meeting.id) } label: {
            HStack(spacing: 14) {
                VoiceBars(color: .live)
                    .frame(width: 44, height: 44)
                    .background(Color.liveInk, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(meeting.title.isEmpty ? "New meeting" : meeting.title)
                        .font(EllieFonts.geist(15.5, weight: 500))
                        .lineLimit(1)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text("Ellie is listening \u{00B7} " + MeetingView.elapsed(from: meeting.startedAt, to: context.date))
                            .textStyle(.caption)
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(Color.liveInk)
                Spacer()
                Text("Open")
                    .font(EllieFonts.geist(13, weight: 500))
                    .foregroundStyle(Color.paper)
                    .padding(.horizontal, 16)
                    .frame(height: 34)
                    .background(Color.liveInk, in: Capsule())
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .background(Color.live, in: RoundedRectangle(cornerRadius: EllieRadius.card, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: EllieRadius.card, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Meeting list

    private func section(_ group: MeetingGroup) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(group.title)
                .textStyle(.label)
                .foregroundStyle(Color.muted)
                .padding(.leading, 14)
                .padding(.bottom, 6)
            ForEach(group.matches, id: \.meeting.id) { match in
                MeetingRow(match: match, isActive: match.meeting.id == activeID) {
                    onOpen(match.meeting.id)
                }
                .contextMenu {
                    Button("Move to Trash", role: .destructive) { onTrash(match.meeting.id) }
                }
            }
        }
        .padding(.bottom, 26)
    }

    /// Nothing saved yet: the elephant, and a line about what Ellie does.
    private var emptyState: some View {
        VStack(spacing: 14) {
            ElephantFace(width: 150)
            Text.accent("Nothing to remember ", "yet", ".", size: 30)
                .padding(.top, 8)
            Text("Start a meeting and Ellie will keep the transcript and your notes, then write them up when you\u{2019}re done.")
                .font(EllieFonts.geist(14.5))
                .lineSpacing(5)
                .foregroundStyle(Color.muted)
                .frame(maxWidth: 420)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    // MARK: Grouping

    struct MeetingGroup {
        let title: String
        let matches: [MeetingSearch.Match]
    }

    /// Today, Yesterday, the weekday for this week, then month and day.
    static func groups(_ matches: [MeetingSearch.Match]) -> [MeetingGroup] {
        var groups: [MeetingGroup] = []
        for match in matches {
            let title = dayTitle(match.meeting.startedAt)
            if groups.last?.title == title {
                groups[groups.count - 1] = MeetingGroup(title: title, matches: groups[groups.count - 1].matches + [match])
            } else {
                groups.append(MeetingGroup(title: title, matches: [match]))
            }
        }
        return groups
    }

    static func dayTitle(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        if let days = calendar.dateComponents([.day], from: date, to: .now).day, days < 7 {
            return date.formatted(.dateTime.weekday(.wide))
        }
        let sameYear = calendar.isDate(date, equalTo: .now, toGranularity: .year)
        return sameYear ? date.formatted(.dateTime.month(.wide).day())
                        : date.formatted(.dateTime.month(.wide).day().year())
    }

    static func partOfDay(_ date: Date = .now) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: "morning"
        case 12..<17: "afternoon"
        default: "evening"
        }
    }
}

/// One meeting in the list: title, a one-line preview, and the time.
private struct MeetingRow: View {
    let match: MeetingSearch.Match
    let isActive: Bool
    let onOpen: () -> Void
    @State private var hovering = false

    private var meeting: Meeting { match.meeting }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        if isActive {
                            // Only shows while searching (otherwise it has the live card).
                            Circle().fill(Color.ink).frame(width: 7, height: 7)
                        }
                        Text(meeting.title.isEmpty ? "New meeting" : meeting.title)
                            .textStyle(.rowTitle)
                            .foregroundStyle(Color.ink)
                            .lineLimit(1)
                    }
                    if let preview {
                        Text(preview)
                            .textStyle(.snippet)
                            .foregroundStyle(Color.muted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 16)
                Text(meeting.startedAt.formatted(date: .omitted, time: .shortened))
                    .font(EllieFonts.geist(12.5))
                    .foregroundStyle(Color.muted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(hovering ? Color.surface : Color.clear,
                        in: RoundedRectangle(cornerRadius: EllieRadius.row, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    /// The search match if searching, otherwise the start of the notes.
    private var preview: String? {
        if let snippet = match.snippet { return snippet }
        let source = meeting.aiNotes.isEmpty ? meeting.myNotes : meeting.aiNotes
        return source.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#-*[] ")) }
            .first { $0.count > 12 }   // skip headings like "Summary"
    }
}

#Preview("Home") {
    @Previewable @State var search = ""
    let now = Date()
    var sync = Meeting(id: "1", title: "Pill design sync", startedAt: now.addingTimeInterval(-3600), endedAt: now)
    sync.aiNotes = "## Summary\nWe settled on a dark pill with a subtle border and a shorter onboarding."
    var oneOnOne = Meeting(id: "2", title: "Weekly 1:1 with Maya", startedAt: now.addingTimeInterval(-86400), endedAt: now)
    oneOnOne.myNotes = "Ask about signing and notarization before the friends release"
    let standup = Meeting(id: "3", title: "Team standup", startedAt: now.addingTimeInterval(-3 * 86400), endedAt: now)
    return ScrollView {
        HomeContent(meetings: [sync, oneOnOne, standup], activeID: nil, searchText: $search)
    }
    .frame(width: 900, height: 640)
    .background(Color.canvas)
}
