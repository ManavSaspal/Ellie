import Foundation
import Observation

/// Listens during a meeting and turns what's said into transcript lines.
/// Two transcribers run side by side: your mic is "You", and the sound your
/// Mac plays (the other people on the call) is "Them".
@Observable
final class MeetingRecorder {
    /// The live, still-changing guess for what each speaker is saying.
    private(set) var partials: [String: String] = [:]
    private(set) var isRecording = false
    /// Set if call audio couldn't start. The mic transcript keeps going without it.
    private(set) var callAudioProblem: String?

    @ObservationIgnored private var mic: MicrophoneSource?
    @ObservationIgnored private var callAudio: SystemAudioSource?
    @ObservationIgnored private var transcribers: [SpeakerTranscriber] = []

    /// Starts listening. Each settled line is handed to `onLine`.
    func start(onLine: @escaping (TranscriptLine) -> Void) async throws {
        guard !isRecording else { return }
        isRecording = true
        callAudioProblem = nil
        do {
            let locale = try await SpeechModel.locale()
            try await SpeechModel.installIfNeeded(for: locale)

            // You: the mic. If this fails, the meeting can't be transcribed.
            let you = try await SpeakerTranscriber(speaker: "You", locale: locale)
            let mic = MicrophoneSource()
            try mic.start(format: you.audioFormat, into: you.input)
            self.mic = mic
            transcribers.append(you)
            try await you.start(
                onPartial: { [weak self] text in self?.partials["You"] = text },
                onLine: onLine
            )

            // Them: the call audio. If this fails, keep going with just the mic.
            do {
                let them = try await SpeakerTranscriber(speaker: "Them", locale: locale)
                let callAudio = SystemAudioSource()
                try callAudio.start(format: them.audioFormat, into: them.input)
                self.callAudio = callAudio
                transcribers.append(them)
                try await them.start(
                    onPartial: { [weak self] text in self?.partials["Them"] = text },
                    onLine: onLine
                )
            } catch {
                callAudioProblem = error.localizedDescription
            }
        } catch {
            await stop()
            throw error
        }
    }

    /// Stops listening and waits for the last words to be transcribed.
    func stop() async {
        mic?.stop()
        mic = nil
        callAudio?.stop()
        callAudio = nil
        for transcriber in transcribers {
            await transcriber.finish()
        }
        transcribers = []
        partials = [:]
        isRecording = false
    }
}
