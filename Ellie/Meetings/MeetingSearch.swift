import Foundation

/// Finds meetings containing some text, in the title, your notes, the AI
/// notes or the transcript. Ignores capitals and accents, so "cafe" finds "Café".
///
/// It simply reads through every meeting in memory. With a few hundred
/// meetings that's instant, so no search index is needed.
enum MeetingSearch {
    struct Match {
        let meeting: Meeting
        /// A short bit of text around the first match, to show in the list.
        let snippet: String?
    }

    static func search(_ query: String, in meetings: [Meeting]) -> [Match] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return meetings.map { Match(meeting: $0, snippet: nil) } }

        return meetings.compactMap { meeting in
            if contains(meeting.title, query) { return Match(meeting: meeting, snippet: nil) }
            let places = [meeting.myNotes, meeting.aiNotes] + meeting.transcript.map { "\($0.speaker): \($0.text)" }
            for text in places {
                if let snippet = snippet(in: text, around: query) {
                    return Match(meeting: meeting, snippet: snippet)
                }
            }
            return nil
        }
    }

    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    private static func contains(_ text: String, _ query: String) -> Bool {
        text.range(of: query, options: options) != nil
    }

    /// About 30 characters either side of the match, on one line.
    private static func snippet(in text: String, around query: String) -> String? {
        guard let match = text.range(of: query, options: options) else { return nil }
        let start = text.index(match.lowerBound, offsetBy: -30, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(match.upperBound, offsetBy: 30, limitedBy: text.endIndex) ?? text.endIndex
        var snippet = text[start..<end]
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        if start > text.startIndex { snippet = "…" + snippet }
        if end < text.endIndex { snippet += "…" }
        return snippet
    }
}
