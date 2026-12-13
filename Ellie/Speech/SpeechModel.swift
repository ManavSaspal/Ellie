import Speech

/// Apple's on-device speech engine (SpeechAnalyzer, new in macOS 26) needs a
/// language model on disk. macOS downloads it once per language and shares it
/// between apps, so after the first time this is instant.
enum SpeechModel {
    enum Problem: LocalizedError {
        case languageNotSupported

        var errorDescription: String? {
            switch self {
            case .languageNotSupported:
                "Apple's speech engine doesn't support your Mac's language yet."
            }
        }
    }

    /// The closest language the speech engine supports to your Mac's language.
    static func locale() async throws -> Locale {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current) else {
            throw Problem.languageNotSupported
        }
        return locale
    }

    /// Downloads the language model if it isn't on this Mac yet.
    static func installIfNeeded(for locale: Locale) async throws {
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
    }
}
