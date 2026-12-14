import Foundation
import Observation

/// Loads and saves meetings as folders of files in ~/Documents/Ellie Meetings.
@Observable
final class MeetingStore {
    /// Newest first.
    private(set) var meetings: [Meeting] = []
    /// The meeting shown in the window.
    var selectedID: String?
    /// The meeting being recorded right now, if any.
    private(set) var activeID: String?
    var problem: String?
    /// Does the listening and transcribing while a meeting is active.
    let recorder = MeetingRecorder()

    let folder: URL

    /// Saving waits for a short pause in typing, so we don't write a file on every keystroke.
    @ObservationIgnored private var pendingSaves: [String: Task<Void, Never>] = [:]

    init(folder: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/Ellie Meetings", isDirectory: true)) {
        self.folder = folder
        load()
    }

    func meeting(_ id: String) -> Meeting? {
        meetings.first { $0.id == id }
    }

    // MARK: Starting and ending

    @discardableResult
    func startMeeting() -> Meeting {
        let now = Date()
        let title = CalendarNamer.currentEventTitle(at: now) ?? "Meeting"
        let meeting = Meeting(id: Self.folderName(for: now), title: title, startedAt: now)
        meetings.insert(meeting, at: 0)
        activeID = meeting.id
        selectedID = meeting.id
        save(meeting.id)

        let id = meeting.id
        Task {
            do {
                try await recorder.start { line in
                    self.update(id) { EchoFilter.add(line, to: &$0.transcript) }
                }
            } catch {
                problem = "Couldn't start the transcript: \(error.localizedDescription)"
            }
        }
        return meeting
    }

    func endMeeting() {
        guard let id = activeID else { return }
        activeID = nil
        update(id) { $0.endedAt = Date() }
        Task {
            // Wait for the last few words to land in the transcript, then save.
            await recorder.stop()
            save(id)
            // Notes are written when you press "Generate notes", like Granola.
        }
    }

    // MARK: AI notes

    /// Meetings whose AI notes are being written right now.
    private(set) var writingNotes: Set<String> = []
    /// Meetings whose AI notes will be written once the internet is back.
    private var waitingForInternet: Set<String> = []
    /// Why writing notes failed, per meeting.
    private(set) var notesProblems: [String: String] = [:]
    /// A stronger model than dictation uses: notes are worth a short wait.
    /// Which one is chosen in Settings.
    var notesProvider: AIProvider { ClaudeCodeProvider(model: NotesModel.saved.rawValue) }

    var notesTemplate: String {
        get { MeetingNotesWriter.loadTemplate(in: folder) }
        set {
            do { try MeetingNotesWriter.saveTemplate(newValue, in: folder) }
            catch { problem = "Couldn't save the notes template: \(error.localizedDescription)" }
        }
    }

    /// Sends the meeting to the AI and saves the notes it writes.
    func writeNotes(for id: String) async {
        guard let meeting = meeting(id), !writingNotes.contains(id) else { return }
        guard !meeting.transcript.isEmpty || !meeting.myNotes.isEmpty else { return }
        writingNotes.insert(id)
        notesProblems[id] = nil
        do {
            let notes = try await MeetingNotesWriter.write(meeting, template: notesTemplate, with: notesProvider)
            update(id) { $0.aiNotes = notes }
            save(id)
        } catch AIProviderError.offline {
            // Your notes and transcript are already saved. Write the AI notes once the internet is back.
            notesProblems[id] = "You're offline. Your notes and transcript are saved, and the AI notes will be written as soon as you're back online."
            if !waitingForInternet.contains(id) {
                waitingForInternet.insert(id)
                Connectivity.whenOnline { [weak self] in
                    self?.waitingForInternet.remove(id)
                    Task { await self?.writeNotes(for: id) }
                }
            }
        } catch {
            notesProblems[id] = error.localizedDescription
        }
        writingNotes.remove(id)
    }

    // MARK: Editing

    /// Changes a meeting in memory and saves it shortly after.
    func update(_ id: String, _ change: (inout Meeting) -> Void) {
        guard let index = meetings.firstIndex(where: { $0.id == id }) else { return }
        change(&meetings[index])
        saveSoon(id)
    }

    /// Moves the meeting's folder to the Trash, so it can still be recovered.
    func moveToTrash(_ id: String) {
        if activeID == id { activeID = nil }
        pendingSaves[id]?.cancel()
        do {
            try FileManager.default.trashItem(at: folder.appendingPathComponent(id), resultingItemURL: nil)
            meetings.removeAll { $0.id == id }
            if selectedID == id { selectedID = nil }
        } catch {
            problem = "Couldn't move the meeting to the Trash: \(error.localizedDescription)"
        }
    }

    // MARK: Files

    private func saveSoon(_ id: String) {
        pendingSaves[id]?.cancel()
        pendingSaves[id] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.save(id)
        }
    }

    func save(_ id: String) {
        pendingSaves[id]?.cancel()
        pendingSaves[id] = nil
        guard let meeting = meeting(id) else { return }
        let dir = folder.appendingPathComponent(id, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Self.encoder.encode(meeting.info).write(to: dir.appendingPathComponent("info.json"), options: .atomic)
            try meeting.myNotes.write(to: dir.appendingPathComponent("my-notes.md"), atomically: true, encoding: .utf8)
            try meeting.transcriptMarkdown.write(to: dir.appendingPathComponent("transcript.md"), atomically: true, encoding: .utf8)
            try meeting.aiNotes.write(to: dir.appendingPathComponent("notes.md"), atomically: true, encoding: .utf8)
            problem = nil
        } catch {
            problem = "Couldn't save the meeting: \(error.localizedDescription)"
        }
    }

    /// Reads every meeting folder. Folders without an info.json are skipped.
    func load() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else { return }
        meetings = names.compactMap { name in
            let dir = folder.appendingPathComponent(name, isDirectory: true)
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("info.json")),
                  let info = try? Self.decoder.decode(Meeting.Info.self, from: data) else { return nil }
            func read(_ file: String) -> String {
                (try? String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)) ?? ""
            }
            return Meeting(id: name, info: info, myNotes: read("my-notes.md"),
                           transcript: Meeting.parseTranscript(read("transcript.md")),
                           aiNotes: read("notes.md"))
        }
        .sorted { $0.startedAt > $1.startedAt }
    }

    private static func folderName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return formatter.string(from: date)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
