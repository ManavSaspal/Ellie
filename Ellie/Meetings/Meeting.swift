import Foundation

/// One meeting, kept as a folder of plain files you can open in any app:
///
///     ~/Documents/Ellie Meetings/2026-11-20 15-30-12/
///         info.json        title and times
///         my-notes.md      the rough notes you type
///         transcript.md    who said what, with timestamps
///         notes.md         the structured notes the AI writes
///
/// No audio is ever saved.
struct Meeting: Identifiable, Hashable {
    /// The folder name. It never changes, even if you rename the meeting.
    let id: String
    var title: String
    var startedAt: Date
    var endedAt: Date?
    var myNotes = ""
    var transcript: [TranscriptLine] = []
    var aiNotes = ""

    var isEnded: Bool { endedAt != nil }
}

/// One line of the transcript, like "You (00:01:23): Let's start."
struct TranscriptLine: Hashable {
    /// Seconds since the meeting started.
    var time: TimeInterval
    /// "You" for your mic, "Them" for the other side of the call.
    var speaker: String
    var text: String
}

// MARK: Turning meetings into files and back

extension Meeting {
    /// What goes in info.json.
    struct Info: Codable {
        var title: String
        var startedAt: Date
        var endedAt: Date?
    }

    var info: Info { Info(title: title, startedAt: startedAt, endedAt: endedAt) }

    init(id: String, info: Info, myNotes: String, transcript: [TranscriptLine], aiNotes: String) {
        self.id = id
        self.title = info.title
        self.startedAt = info.startedAt
        self.endedAt = info.endedAt
        self.myNotes = myNotes
        self.transcript = transcript
        self.aiNotes = aiNotes
    }

    /// The transcript as readable Markdown, one line per thing said.
    var transcriptMarkdown: String {
        transcript.map { "**\($0.speaker)** (\(Self.clock($0.time))): \($0.text)" }
            .joined(separator: "\n\n")
    }

    /// Reads transcript.md back into lines.
    static func parseTranscript(_ markdown: String) -> [TranscriptLine] {
        guard let pattern = try? NSRegularExpression(pattern: #"^\*\*(.+?)\*\* \((\d+):(\d\d):(\d\d)\): (.*)$"#) else { return [] }
        return markdown.components(separatedBy: "\n").compactMap { line in
            let range = NSRange(line.startIndex..., in: line)
            guard let match = pattern.firstMatch(in: line, range: range) else { return nil }
            func group(_ i: Int) -> String { Range(match.range(at: i), in: line).map { String(line[$0]) } ?? "" }
            // Split into steps: as one expression, Xcode 26.6's compiler gives up on it.
            let hours = Double(group(2)) ?? 0, minutes = Double(group(3)) ?? 0, secs = Double(group(4)) ?? 0
            let seconds = hours * 3600 + minutes * 60 + secs
            return TranscriptLine(time: seconds, speaker: group(1), text: group(5))
        }
    }

    /// 83 seconds becomes "00:01:23".
    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        return String(format: "%02d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }
}
