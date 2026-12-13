import Foundation

/// How much Ellie tidies what you say. Applies to every dictation.
enum CleanupLevel: String, CaseIterable, Identifiable {
    /// Exactly what you said, with only the speech engine's punctuation.
    case none
    /// Removes filler words and fixes small slips, instantly, on your Mac.
    case light
    /// Claude edits for clarity and conciseness. Takes a few seconds.
    case medium

    var id: String { rawValue }

    var name: String {
        switch self {
        case .none: "None"
        case .light: "Light"
        case .medium: "Medium"
        }
    }

    var summary: String {
        switch self {
        case .none: "Exactly what you said, slips and all."
        case .light: "Removes filler words and fixes small slips. Instant, on your Mac."
        case .medium: "Claude edits for clarity and conciseness. Takes a few seconds."
        }
    }

    /// Examples for Settings and onboarding (Ellie's own, not anyone else's).
    var example: String {
        switch self {
        case .none: "um so the pottery class is on saturday i think at at ten and uh can you bring the the clay tools"
        case .light: "So the pottery class is on Saturday, I think at ten, and can you bring the clay tools?"
        case .medium: "Pottery class is Saturday at ten. Can you bring the clay tools?"
        }
    }

    var usesClaude: Bool { self == .medium }

    static var saved: CleanupLevel {
        get {
            if let raw = UserDefaults.standard.string(forKey: "cleanupLevel"), let level = CleanupLevel(rawValue: raw) {
                return level
            }
            // Before levels existed, "AI cleanup" on meant Claude was tidying.
            return UserDefaults.standard.bool(forKey: "aiCleanupEnabled") ? .medium : .light
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "cleanupLevel") }
    }
}
