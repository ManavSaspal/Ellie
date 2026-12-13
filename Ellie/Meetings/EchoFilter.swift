import Foundation

/// Adds transcript lines in time order, and drops echoes.
///
/// The echo problem: without headphones, the other people's voices come out
/// of your speakers and into your mic. Ellie then hears them twice: once from
/// the call audio ("Them") and again from your mic ("You"). An echo is a "You"
/// line that says nearly the same words as a "Them" line from a few seconds
/// around it. Those get dropped, whichever of the two arrives first.
enum EchoFilter {
    /// How far apart in time two lines can be and still count as an echo.
    static let window: TimeInterval = 10
    /// How many of the "You" line's words must also be in the "Them" line.
    static let overlap = 0.6

    static func add(_ line: TranscriptLine, to transcript: inout [TranscriptLine]) {
        // Only the last stretch of the meeting matters for echoes.
        let recent = transcript.indices.suffix(20)

        if line.speaker == "You" {
            let isEcho = recent.contains { index in
                let other = transcript[index]
                return other.speaker == "Them" && abs(other.time - line.time) < window && isEchoOf(line, other)
            }
            if isEcho { return }
        } else if line.speaker == "Them" {
            // The echo may have arrived first: take it back out.
            let echoes = recent.filter { index in
                let other = transcript[index]
                return other.speaker == "You" && abs(other.time - line.time) < window && isEchoOf(other, line)
            }
            for index in echoes.reversed() { transcript.remove(at: index) }
        }

        // Two transcribers run side by side, so lines can arrive slightly out
        // of order. Slot each one in by when it was said.
        let position = transcript.lastIndex { $0.time <= line.time }.map { $0 + 1 } ?? 0
        transcript.insert(line, at: position)
    }

    /// Is `you` mostly the same words as `them`? Short replies like "yeah"
    /// or "sounds good" are never treated as echoes: you may well have said them.
    static func isEchoOf(_ you: TranscriptLine, _ them: TranscriptLine) -> Bool {
        let youWords = NoteAuthorship.words(you.text)
        guard youWords.count >= 3 else { return false }
        let shared = youWords.intersection(NoteAuthorship.words(them.text)).count
        return Double(shared) / Double(youWords.count) >= overlap
    }
}
