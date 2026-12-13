import AppKit
import ApplicationServices
import NaturalLanguage

/// The kind of app you're dictating into. Each kind gets its own style.
enum AppKind: String, CaseIterable, Identifiable {
    case personal, work, email, other

    var id: String { rawValue }

    var name: String {
        switch self {
        case .personal: "Personal messages"
        case .work: "Work messages"
        case .email: "Email"
        case .other: "Other"
        }
    }

    var appsDescription: String {
        switch self {
        case .personal: "WhatsApp, Messages, Telegram, Discord, Signal, Instagram"
        case .work: "Slack, Teams, LinkedIn"
        case .email: "Mail, Gmail, Outlook, Spark, Superhuman"
        case .other: "Everything else: notes, docs, browsers, code"
        }
    }

    /// Which styles make sense for this kind.
    var styles: [DictationStyle] {
        switch self {
        case .personal: [.formal, .casual, .veryCasual]
        case .work, .email: [.formal, .casual, .excited]
        case .other: [.formal, .casual]
        }
    }

    /// An example message in this kind of app, written by Ellie.
    var example: String {
        switch self {
        case .personal: "Hey, are we still on for pottery on Saturday? I can bring snacks."
        case .work: "Quick heads up, the new onboarding deck is ready for review."
        case .email: "Hi Priya, thanks for sending the brief over. I'll share first sketches by Thursday. Best, Saathvika"
        case .other: "Remember to book the venue and send the invites before Friday."
        }
    }

    var style: DictationStyle {
        get {
            let raw = UserDefaults.standard.string(forKey: "style.\(rawValue)") ?? ""
            return DictationStyle(rawValue: raw).flatMap { styles.contains($0) ? $0 : nil } ?? defaultStyle
        }
        nonmutating set { UserDefaults.standard.set(newValue.rawValue, forKey: "style.\(rawValue)") }
    }

    private var defaultStyle: DictationStyle {
        switch self {
        case .personal, .work: .casual
        case .email, .other: .formal
        }
    }

    // MARK: Telling which kind of app is in front

    private static let byBundleID: [String: AppKind] = [
        "net.whatsapp.WhatsApp": .personal, "desktop.WhatsApp": .personal,
        "com.apple.MobileSMS": .personal, "ru.keepcoder.Telegram": .personal, "com.tdesktop.Telegram": .personal,
        "com.hnc.Discord": .personal, "org.whispersystems.signal-desktop": .personal,
        "com.facebook.archon": .personal, "com.facebook.archon.developerID": .personal,
        "com.tinyspeck.slackmacgap": .work, "com.microsoft.teams2": .work, "com.microsoft.teams": .work,
        "com.apple.mail": .email, "com.microsoft.Outlook": .email, "com.readdle.SparkDesktop": .email,
        "com.readdle.smartemail-Mac": .email, "com.superhuman.electron": .email,
        "com.mimestream.Mimestream": .email, "it.bloop.airmail2": .email,
    ]

    /// Web apps, recognized by the browser window's title.
    private static let byWindowTitle: [(text: String, kind: AppKind)] = [
        ("Gmail", .email), ("Outlook", .email), ("Proton Mail", .email), ("Yahoo Mail", .email),
        ("Slack", .work), ("Microsoft Teams", .work), ("LinkedIn", .work),
        ("WhatsApp", .personal), ("Messenger", .personal), ("Instagram", .personal),
        ("Telegram", .personal), ("Discord", .personal),
    ]

    private static let browsers: Set<String> = [
        "com.google.Chrome", "com.apple.Safari", "company.thebrowser.Browser", "com.brave.Browser",
        "com.microsoft.edgemac", "org.mozilla.firefox", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
    ]

    /// The kind of the frontmost app. For browsers, it reads the window title
    /// (through Accessibility, which Ellie already has) to spot Gmail or Slack.
    static func frontmost() -> AppKind {
        guard let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier else { return .other }
        if let kind = byBundleID[id] { return kind }
        guard browsers.contains(id), let title = focusedWindowTitle(of: app) else { return .other }
        return byWindowTitle.first { title.localizedCaseInsensitiveContains($0.text) }?.kind ?? .other
    }

    private static func focusedWindowTitle(of app: NSRunningApplication) -> String? {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window else { return nil }
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success else {
            return nil
        }
        return title as? String
    }
}

/// How your words are punctuated and capitalized in a kind of app. These
/// are simple, instant rules on your Mac: no AI involved.
enum DictationStyle: String, CaseIterable, Identifiable {
    case formal, casual, veryCasual, excited

    var id: String { rawValue }

    var name: String {
        switch self {
        case .formal: "Formal"
        case .casual: "Casual"
        case .veryCasual: "Very casual"
        case .excited: "Excited!"
        }
    }

    var summary: String {
        switch self {
        case .formal: "Capitals and full punctuation"
        case .casual: "Capitals, lighter punctuation"
        case .veryCasual: "No capitals, lighter punctuation"
        case .excited: "More exclamation marks"
        }
    }

    func apply(to text: String, in kind: AppKind) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return t }
        if kind == .email { return email(t) }
        switch self {
        case .formal:
            t = Self.endWithPunctuation(t)
        case .casual:
            t = Self.dropGreetingComma(Self.dropFinalPeriod(t))
        case .veryCasual:
            t = Self.lowercaseSentenceStarts(Self.dropGreetingComma(Self.dropFinalPeriod(t)))
        case .excited:
            t = Self.exclaim(t)
        }
        return t
    }

    /// Emails keep their periods in every style. Formal and Excited put the
    /// greeting and sign-off on their own lines; Casual keeps the greeting
    /// inline ("Hi Priya, thanks for...").
    private func email(_ t: String) -> String {
        let parts = Self.emailParts(t)
        var body = Self.endWithPunctuation(LocalCleanup.capitalizeFirstLetter(parts.body))
        if self == .excited { body = Self.exclaim(body) }
        let signOff = parts.signOff
        guard let greeting = parts.greeting else {
            return [body, signOff].compactMap { $0 }.joined(separator: "\n\n")
        }
        if self == .casual {
            // "Hi Priya, thanks for..." on one line.
            let first = body.prefix(1).lowercased() + body.dropFirst()
            return [greeting + " " + first, signOff].compactMap { $0 }.joined(separator: "\n\n")
        }
        return [greeting, body, signOff].compactMap { $0 }.joined(separator: "\n\n")
    }

    // MARK: Rules

    private static func dropFinalPeriod(_ t: String) -> String {
        t.hasSuffix(".") && !t.hasSuffix("...") ? String(t.dropLast()) : t
    }

    /// "Hey, are you free" becomes "Hey are you free", as people type in chats.
    private static func dropGreetingComma(_ t: String) -> String {
        t.replacingOccurrences(of: #"^(?i)(hey|hi|hello|ok|okay|yeah|yes|no|so|oh)(\s+\w+)?,\s"#,
                               with: "$1$2 ", options: .regularExpression)
    }

    /// Lowercases the first letter of each sentence, but keeps "I" and
    /// words that are capitalized mid-sentence (names) as they are.
    private static func lowercaseSentenceStarts(_ t: String) -> String {
        // Names (people, places, companies) keep their capitals: Apple's
        // language tools can tell "Maya said" from "Okay, see you".
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = t
        var nameStarts = Set<Int>()
        tagger.enumerateTags(in: t.startIndex..<t.endIndex, unit: .word, scheme: .nameType,
                             options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, range in
            if let tag, [.personalName, .placeName, .organizationName].contains(tag) {
                nameStarts.insert(t.distance(from: t.startIndex, to: range.lowerBound))
            }
            return true
        }
        var result = ""
        var atStart = true
        var chars = Array(t)
        for i in chars.indices {
            let c = chars[i]
            if atStart && c.isLetter {
                let nextIsWordEnd = i + 1 >= chars.count || !chars[i + 1].isLetter
                let isI = c == "I" && (nextIsWordEnd || chars[i + 1] == "'")
                if !isI && !nameStarts.contains(i) { chars[i] = Character(c.lowercased()) }
                atStart = false
            } else if ".!?".contains(c) {
                atStart = true
            }
            result.append(chars[i])
        }
        return result
    }

    private static func endWithPunctuation(_ t: String) -> String {
        guard let last = t.last, !".!?".contains(last) else { return t }
        return t + "."
    }

    /// The last sentence ends with "!" instead of ".".
    private static func exclaim(_ t: String) -> String {
        if t.hasSuffix(".") && !t.hasSuffix("...") { return String(t.dropLast()) + "!" }
        if let last = t.last, !"!?".contains(last) { return t + "!" }
        return t
    }

    /// Splits "Hi Priya, thanks for the brief. Best, Saathvika" into its
    /// greeting ("Hi Priya,"), body, and sign-off ("Best,\nSaathvika").
    private static func emailParts(_ t: String) -> (greeting: String?, body: String, signOff: String?) {
        var body = t
        var greeting: String?
        var signOff: String?
        if let match = body.range(of: #"^(?i)(hi|hey|hello|dear|good morning|good afternoon)\s+[\p{L}'-]+,\s*"#,
                                  options: .regularExpression) {
            greeting = String(body[match]).trimmingCharacters(in: .whitespaces)
            body = String(body[match.upperBound...])
        }
        if let match = body.range(of: #"(?i)[,.!]?\s*\b(best regards|kind regards|best|thanks|thank you|cheers|regards|warmly),?\s+([\p{L}'-]+)[.!]?$"#,
                                   options: .regularExpression) {
            let words = String(body[match]).trimmingCharacters(in: CharacterSet(charactersIn: " ,.!"))
            if let comma = words.firstIndex(of: ",") {
                signOff = String(words[..<comma]) + ",\n" + words[words.index(after: comma)...].trimmingCharacters(in: .whitespaces)
            } else if let space = words.lastIndex(of: " ") {
                signOff = String(words[..<space]) + ",\n" + words[words.index(after: space)...]
            }
            body = String(body[..<match.lowerBound])
        }
        return (greeting, body.trimmingCharacters(in: .whitespaces), signOff)
    }
}
