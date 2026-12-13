import Foundation

/// Works out which lines of the AI notes came from your own rough notes, so
/// they can be shown dark while the AI's additions are shown grey (the
/// Granola way).
///
/// How: the AI is asked to keep your lines word for word. Here we compare
/// each line of its notes with each of your lines by their words, ignoring
/// capitals, punctuation and Markdown symbols. If most of your line's words
/// are in it, it's yours.
struct NoteAuthorship {
    private let myLines: [Set<String>]

    init(myNotes: String) {
        myLines = myNotes.components(separatedBy: "\n")
            .map(Self.words)
            .filter { !$0.isEmpty }
    }

    func isMine(_ line: String) -> Bool {
        let words = Self.words(line)
        guard !words.isEmpty else { return false }
        return myLines.contains { mine in
            let shared = mine.intersection(words).count
            // Short notes ("ship date") must match fully; longer ones mostly.
            let needed = mine.count <= 3 ? mine.count : Int((Double(mine.count) * 0.7).rounded(.up))
            // And the line shouldn't be much longer than yours, or it's the AI's
            // sentence that happens to contain your words.
            return shared >= needed && words.count <= mine.count + max(2, mine.count / 2)
        }
    }

    /// "- [ ] **Ship** date??" becomes ["ship", "date"].
    static func words(_ text: String) -> Set<String> {
        let lowered = text.lowercased()
        let cleaned = lowered.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return Set(String(cleaned).split(separator: " ").map(String.init).filter { $0.count > 1 || Int($0) != nil })
    }
}
