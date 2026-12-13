import Foundation

/// Fast cleanup that runs instantly on your Mac, no AI involved.
///
/// Apple's speech engine already adds punctuation and capitals. This fixes
/// the most common leftovers of speaking out loud. It's simple pattern
/// matching, so it's predictable but not clever: AI cleanup handles the
/// subtle cases.
enum LocalCleanup {
    static func clean(_ raw: String) -> String {
        var text = raw
        text = applyScratchThat(text)
        text = removeFillers(text)
        text = removeRepeatedWords(text)
        text = tidyPunctuation(text)
        text = capitalizeFirstLetter(text)
        return text
    }

    /// "Let's meet Tuesday. Scratch that. Let's meet Wednesday."
    /// becomes "Let's meet Wednesday."
    /// Removes the sentence just before each "scratch that".
    static func applyScratchThat(_ text: String) -> String {
        var result = text
        while let phrase = result.range(of: "scratch that", options: .caseInsensitive) {
            let before = result[..<phrase.lowerBound]
            // Walk back from "scratch that", skipping the punctuation right before
            // it, to the end of the previous sentence.
            let trimmed = before.trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?"))
            let sentenceStart = trimmed.lastIndex(where: { ".!?".contains($0) })
                .map { trimmed.index(after: $0) } ?? trimmed.startIndex
            let kept = String(trimmed[..<sentenceStart])
            var after = String(result[phrase.upperBound...])
            after = String(after.drop(while: { " ,.!?".contains($0) }))
            result = kept.isEmpty ? after : kept + " " + after
        }
        return result
    }

    /// Removes "um", "uh", "erm", "hmm" and their stretched versions ("ummm").
    static func removeFillers(_ text: String) -> String {
        // Also takes the comma around it, so "is, uh, good" becomes "is good".
        replace(#"(?:,\s*)?\b(?:u+m+|u+h+|u+h+m+|e+r+m+|h+m+|m{2,})\b,?"#, in: text, with: " ")
    }

    /// "I I think the the plan" becomes "I think the plan".
    static func removeRepeatedWords(_ text: String) -> String {
        replace(#"\b(\w+)(?:\s+\1\b)+"#, in: text, with: "$1")
    }

    static func tidyPunctuation(_ text: String) -> String {
        var t = text
        t = replace(#"\s+([,.!?])"#, in: t, with: "$1")         // "word ," -> "word,"
        t = replace(#",\s*([.!?])"#, in: t, with: "$1")          // "word,." -> "word."
        t = replace(#"([.!?])\s*[,.]"#, in: t, with: "$1")       // ".," or ". ." left behind by removed words
        t = replace(#"\s{2,}"#, in: t, with: " ")                // double spaces
        t = replace(#"^[\s,.]+"#, in: t, with: "")               // stray punctuation at the start
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func capitalizeFirstLetter(_ text: String) -> String {
        guard let first = text.first, first.isLowercase else { return text }
        return first.uppercased() + text.dropFirst()
    }

    private static func replace(_ pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }
}
