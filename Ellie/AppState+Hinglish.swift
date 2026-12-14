import Foundation

extension AppState {
    /// Cleanup for Hinglish dictation, in place of the English cleanup (which
    /// would drop English phrases or translate). WhatsApp Roman at Medium gets
    /// Claude's respelling; everything else stays as Whisper wrote it. Never
    /// waits for the internet: offline, the on-Mac spelling is used.
    func cleanUpHinglish(_ raw: String, style: HinglishOutputStyle) async -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard style == .whatsAppRoman, cleanupLevel.usesClaude, !text.isEmpty else { return text }
        let clock = ContinuousClock()
        let started = clock.now
        let respelled = await HinglishText.whatsAppStyle(text, with: aiProvider)
        lastAIDelay = clock.now - started
        return respelled
    }
}
