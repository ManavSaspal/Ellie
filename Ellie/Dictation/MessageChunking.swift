import AppKit
import NaturalLanguage

/// "Split into messages": in chat apps, one dictation can become several
/// separate messages, the way people actually text. Like Wispr Flow's
/// Message Preview. Off by default; turned on in Settings.
enum MessageChunking {
    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "splitIntoMessages") }
        set { UserDefaults.standard.set(newValue, forKey: "splitIntoMessages") }
    }

    /// Show the bubbles first and send with a click (on by default), or send
    /// straight away.
    static var previewFirst: Bool {
        get { UserDefaults.standard.object(forKey: "previewMessages") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "previewMessages") }
    }

    // MARK: Chat apps

    /// Splitting only happens in these apps. Everywhere else Return means
    /// "new line" (or "submit"), so dictation pastes as one block as usual.
    private static let chatApps: [(bundleID: String, name: String)] = [
        ("net.whatsapp.WhatsApp", "WhatsApp"),
        ("desktop.WhatsApp", "WhatsApp"),
        ("com.apple.MobileSMS", "Messages"),
        ("com.tinyspeck.slackmacgap", "Slack"),
        ("ru.keepcoder.Telegram", "Telegram"),
        ("com.tdesktop.Telegram", "Telegram"),
        ("com.hnc.Discord", "Discord"),
        ("org.whispersystems.signal-desktop", "Signal"),
        ("com.facebook.archon.developerID", "Messenger"),
        ("com.facebook.archon", "Messenger"),
    ]

    /// The chat app in front, if the frontmost app is one.
    static func frontmostChatApp() -> (app: NSRunningApplication, name: String)? {
        guard let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier,
              let match = chatApps.first(where: { $0.bundleID == id }) else { return nil }
        return (app, match.name)
    }

    // MARK: Splitting

    /// Saying "new message" (or "next message") always starts a new message.
    static let spokenBreak = #"(?i)\s*\b(?:new|next) message\b[,.!?:]?\s*"#

    /// Splits text into messages without AI: at "new message", and at the end
    /// of each sentence. Very short sentences ("Ok." "Sounds good.") stay
    /// with their neighbor instead of becoming lonely one-word messages.
    static func split(_ text: String) -> [String] {
        let parts = text.replacingOccurrences(of: spokenBreak, with: "\u{1E}", options: .regularExpression)
            .components(separatedBy: "\u{1E}")
        return parts.flatMap { splitSentences($0) }
            // A comma left dangling before "new message" ("free tonight, new message") goes.
            .map { $0.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;:"))) }
            .map { LocalCleanup.capitalizeFirstLetter($0) }
            .filter { !$0.isEmpty }
    }

    private static func splitSentences(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var sentences: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            sentences.append(text[range].trimmingCharacters(in: .whitespacesAndNewlines))
            return true
        }
        var messages: [String] = []
        for sentence in sentences where !sentence.isEmpty {
            let isShort = wordCount(sentence) <= 3
            if let last = messages.last, isShort || wordCount(last) <= 3 {
                messages[messages.count - 1] = last + " " + sentence
            } else {
                messages.append(sentence)
            }
        }
        return messages
    }

    private static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }
}
