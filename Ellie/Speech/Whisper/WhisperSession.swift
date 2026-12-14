import AVFoundation
import Speech

/// One dictation, whichever speech engine hears it.
protocol SpeechSession: AnyObject {
    func start(locale: Locale) async throws
    func finish() async throws -> String
    func cancel() async
}

extension DictationSession: SpeechSession {}

/// One Hinglish dictation, transcribed by Whisper.
///
/// Unlike Apple's engine, Whisper can't listen as you speak: it needs the
/// whole recording. So the mic audio is kept in memory while you talk, and
/// handed to Whisper when you let go. It's only written to disk for the
/// second or two Whisper is reading it, then deleted.
final class WhisperSession: SpeechSession {
    /// How the text comes out, fixed when the dictation starts.
    let outputStyle = HinglishOutputStyle.saved

    private let mic = MicrophoneSource()
    private var audioInput: AsyncStream<AnalyzerInput>.Continuation?
    private var recording: Task<[Float], Never>?

    /// Starts the mic. The locale is Apple's; Whisper is always told it's Hindi.
    func start(locale: Locale) async throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(WAV.sampleRate),
                                         channels: 1, interleaved: false) else {
            throw MicrophoneSource.Problem.audioFormat
        }
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        audioInput = continuation
        // Collect each chunk as it arrives, already converted to 16 kHz mono.
        recording = Task {
            var samples: [Float] = []
            for await input in stream {
                let buffer = input.buffer
                guard let channel = buffer.floatChannelData?[0] else { continue }
                samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
            }
            return samples
        }
        try mic.start(format: format, into: continuation)
        // If the model was unloaded after a quiet spell, load it while you talk.
        WhisperServer.shared.warmUp()
    }

    /// Stops the mic and returns what Whisper heard, in the chosen output style.
    func finish() async throws -> String {
        mic.stop()
        audioInput?.finish()
        let samples = await recording?.value ?? []
        recording = nil
        guard WhisperCLI.hasSpeech(samples) else { return "" }
        let heard = try await WhisperCLI.transcribe(samples: samples)
        // Step one of WhatsApp Roman happens here, on this Mac, so even the
        // history and anything copied after Esc are in English letters.
        return outputStyle == .whatsAppRoman ? HinglishText.romanize(heard) : HinglishText.fixUrdu(heard)
    }

    /// Stops the mic and throws the audio away.
    func cancel() async {
        mic.stop()
        audioInput?.finish()
        recording?.cancel()
        recording = nil
    }
}
