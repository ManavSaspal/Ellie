import Foundation
import Speech

/// Your words: names, jargon and spellings Ellie should get right, plus
/// replacements like "btw → by the way". Used in dictation, live meeting
/// transcripts and Claude's meeting notes.
///
/// It's a plain file, Dictionary.md, next to your meetings, one entry per line:
///
///     Koshiqa
///     Figma Config
///     btw -> by the way
///
/// Lines starting with # are comments.
enum PersonalDictionary {
    struct Entry: Hashable, Identifiable {
        var word: String
        /// For a replacement: what `word` turns into. Nil for a plain word.
        var replacement: String?
        var id: String { word + "→" + (replacement ?? "") }
    }

    static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/Ellie Meetings/Dictionary.md")
    }

    static func load() -> [Entry] {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        return text.components(separatedBy: "\n").compactMap { line in
            let line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            for arrow in ["->", "→"] where line.contains(arrow) {
                let parts = line.components(separatedBy: arrow).map { $0.trimmingCharacters(in: .whitespaces) }
                guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
                return Entry(word: parts[0], replacement: parts[1])
            }
            return Entry(word: line, replacement: nil)
        }
    }

    static func save(_ entries: [Entry]) throws {
        let header = "# Ellie's dictionary. One word or name per line, or a replacement like: btw -> by the way\n"
        let lines = entries.map { entry in
            entry.replacement.map { "\(entry.word) -> \($0)" } ?? entry.word
        }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (header + lines.joined(separator: "\n") + "\n").write(to: fileURL, atomically: true, encoding: .utf8)
    }

    // MARK: Using it

    /// Words for the speech engine to listen out for. Apple's engine takes a
    /// list of likely words ("contextual strings") and favors them while
    /// you speak, so names come out right the first time.
    static func speechContext() -> AnalysisContext? {
        let words = load().map { $0.replacement ?? $0.word }
        guard !words.isEmpty else { return nil }
        let context = AnalysisContext()
        context.contextualStrings[.general] = words
        return context
    }

    /// Applies replacements ("btw" becomes "by the way") and fixes the
    /// capitalization of dictionary words ("koshiqa" becomes "Koshiqa").
    static func apply(to text: String, entries: [Entry] = load()) -> String {
        var result = text
        for entry in entries {
            let target = entry.replacement ?? entry.word
            let pattern = "(?i)(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: entry.word) + "(?![\\p{L}\\p{N}])"
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            result = regex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..., in: result),
                                                    withTemplate: NSRegularExpression.escapedTemplate(for: target))
        }
        return result
    }

    /// A line for Claude's instructions, so AI cleanup and meeting notes
    /// spell your words your way. Empty if the dictionary is empty.
    static func promptHint(entries: [Entry] = load()) -> String {
        let words = entries.map { $0.replacement ?? $0.word }
        guard !words.isEmpty else { return "" }
        return "\nSpell these names and terms exactly like this when they come up: " + words.joined(separator: ", ") + "."
    }
}
