import AVFoundation
import Speech

/// One dictation, from pressing the hotkey to getting text back.
///
/// While you speak, mic audio streams straight into Apple's speech engine, so
/// most of the transcribing is already done by the time you let go. Audio is
/// only held in memory and is never saved or sent anywhere.
final class DictationSession {
    private let mic = MicrophoneSource()
    private var analyzer: SpeechAnalyzer?
    private var audioInput: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<String, Error>?

    /// Starts the mic and the speech engine.
    func start(locale: Locale) async throws {
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        // Listen out for the words in your dictionary.
        if let context = PersonalDictionary.speechContext() { try? await analyzer.setContext(context) }

        // The speech engine wants audio in a particular format (sample rate,
        // channels). Mics vary, so each chunk gets converted on the way in.
        guard let speechFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw MicrophoneSource.Problem.audioFormat
        }

        // A stream is like a conveyor belt: the mic puts audio chunks on one
        // end, the speech engine takes them off the other.
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        audioInput = continuation

        // Start the mic first so the first words aren't lost while the speech
        // engine warms up. Chunks wait on the belt until it's ready.
        try mic.start(format: speechFormat, into: continuation)

        // Collect the text as the speech engine produces it.
        results = Task {
            var text = ""
            for try await result in transcriber.results {
                text += String(result.text.characters)
            }
            return text
        }
        try await analyzer.start(inputSequence: stream)
    }

    /// Stops the mic and returns everything that was said.
    func finish() async throws -> String {
        mic.stop()
        audioInput?.finish()
        try await analyzer?.finalizeAndFinishThroughEndOfInput()
        let text = try await results?.value ?? ""
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Stops everything and throws away the audio, for when something went wrong.
    func cancel() async {
        mic.stop()
        audioInput?.finish()
        await analyzer?.cancelAndFinishNow()
        results?.cancel()
    }
}
