import Foundation

/// Anything that can run a prompt through an AI, using the user's own login.
///
/// Claude Code is the first one. Codex or Gemini CLI could be added later by
/// writing another type that follows these same rules, without touching the
/// rest of Ellie.
protocol AIProvider {
    /// Shown in menus and settings, like "Claude Code".
    var name: String { get }

    /// Sends `text` to the AI with `instructions` and returns its reply.
    func complete(instructions: String, text: String, timeout: Duration) async throws -> String
}

enum AIProviderError: LocalizedError {
    case notInstalled(String)
    case failed(String)
    case timedOut
    case offline

    var errorDescription: String? {
        switch self {
        case .notInstalled(let name): "\(name) isn't installed."
        case .failed(let detail): "The AI step failed: \(detail)"
        case .timedOut: "The AI took too long to answer."
        case .offline: "You're offline, so the AI step was skipped."
        }
    }
}
