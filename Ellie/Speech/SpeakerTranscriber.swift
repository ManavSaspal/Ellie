import AVFoundation
import Speech

/// Transcribes one audio source live, labeled with who's speaking ("You"
/// for the mic, "Them" for the call). A meeting runs one of these per side.
///
/// Unlike dictation, it reports two kinds of results:
/// - partial: Apple's best guess so far, which keeps changing as you speak
///   (shown greyed out at the bottom of the transcript)
/// - final: settled text, which becomes a transcript line
final class SpeakerTranscriber {
    let speaker: String
    /// The audio format this transcriber wants. Sources convert to it.
    let audioFormat: AVAudioFormat
    /// Where sources put audio chunks.
    let input: AsyncStream<AnalyzerInput>.Continuation

    private let transcriber: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private let stream: AsyncStream<AnalyzerInput>
    private var results: Task<Void, Error>?

    init(speaker: String, locale: Locale) async throws {
        self.speaker = speaker
        transcriber = SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [.volatileResults],   // live partial guesses
            attributeOptions: [.audioTimeRange]     // when each phrase was said
        )
        analyzer = SpeechAnalyzer(modules: [transcriber])
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw MicrophoneSource.Problem.audioFormat
        }
        audioFormat = format
        (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
    }

    /// Starts transcribing. Callbacks arrive on the main thread.
    func start(onPartial: @escaping (String) -> Void, onLine: @escaping (TranscriptLine) -> Void) async throws {
        // Listen out for the words in your dictionary.
        if let context = PersonalDictionary.speechContext() { try? await analyzer.setContext(context) }
        let speaker = speaker
        results = Task { [transcriber] in
            for try await result in transcriber.results {
                let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                if result.isFinal {
                    onPartial("")
                    if !text.isEmpty {
                        // Seconds from when this source started, which is when the meeting started.
                        let fixed = PersonalDictionary.apply(to: text)
                        onLine(TranscriptLine(time: result.range.start.seconds, speaker: speaker, text: fixed))
                    }
                } else {
                    onPartial(text)
                }
            }
        }
        try await analyzer.start(inputSequence: stream)
    }

    /// Finishes transcribing whatever audio is left, then stops.
    func finish() async {
        input.finish()
        try? await analyzer.finalizeAndFinishThroughEndOfInput()
        _ = try? await results?.value
    }
}
