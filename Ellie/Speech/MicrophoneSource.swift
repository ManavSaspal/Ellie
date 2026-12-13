import AVFoundation
import Speech

/// Streams the mic into Apple's speech engine. Used by both dictation and
/// meetings.
///
/// AVAudioEngine is Apple's audio toolkit, and its "input node" is the mic.
/// We attach a "tap" to it: a callback that receives a small chunk of sound
/// many times a second. Each chunk is converted to the format the speech
/// engine wants and put on a conveyor belt (an `AsyncStream`) for it.
/// Audio only ever lives in memory.
final class MicrophoneSource {
    enum Problem: LocalizedError {
        case noMicrophone
        case audioFormat

        var errorDescription: String? {
            switch self {
            case .noMicrophone: "Ellie couldn't find a working microphone."
            case .audioFormat: "Ellie couldn't prepare the mic audio for the speech engine."
            }
        }
    }

    private let engine = AVAudioEngine()
    private var speechFormat: AVAudioFormat?
    private var output: AsyncStream<AnalyzerInput>.Continuation?
    private var configObserver: NSObjectProtocol?
    private var isRunning = false

    /// Starts the mic. Converted chunks go into `output` until `stop()`.
    func start(format speechFormat: AVAudioFormat, into output: AsyncStream<AnalyzerInput>.Continuation) throws {
        self.speechFormat = speechFormat
        self.output = output
        try attach()
        isRunning = true

        // When the mic changes mid-meeting (AirPods connect, a headset is
        // plugged in, you pick another input), macOS stops the engine and
        // sends this notice. Without handling it, the transcript would go
        // silent. So: re-attach to whatever the mic is now and carry on.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reattach() }
        }
    }

    func stop() {
        isRunning = false
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    /// Hooks the tap onto the current mic, in the mic's current format.
    private func attach() throws {
        guard let speechFormat, let output else { return }
        let mic = engine.inputNode
        let micFormat = mic.outputFormat(forBus: 0)
        guard micFormat.sampleRate > 0, micFormat.channelCount > 0 else { throw Problem.noMicrophone }
        guard let converter = AudioChunkConverter(from: micFormat, to: speechFormat) else { throw Problem.audioFormat }

        mic.removeTap(onBus: 0)   // a leftover tap would make installing a new one crash
        mic.installTap(onBus: 0, bufferSize: 1024, format: micFormat,
                       block: Self.makeTap(converter: converter, output: output))
        engine.prepare()
        try engine.start()
    }

    private func reattach() {
        guard isRunning else { return }
        engine.stop()
        // The new device can take a moment to be ready, so try a few times.
        Task {
            for attempt in 1...5 {
                guard isRunning else { return }
                do {
                    try attach()
                    return
                } catch {
                    try? await Task.sleep(for: .milliseconds(300 * attempt))
                }
            }
        }
    }

    /// The tap runs on the mic's own audio thread, not the main thread, so
    /// it's built here, outside the main-thread world of the rest of the app.
    nonisolated private static func makeTap(
        converter: AudioChunkConverter,
        output: AsyncStream<AnalyzerInput>.Continuation
    ) -> AVAudioNodeTapBlock {
        return { buffer, _ in
            MicLevel.shared.measure(buffer)
            guard let converted = converter.convert(buffer) else { return }
            output.yield(AnalyzerInput(buffer: converted))
        }
    }
}

/// How loud the mic is right now, from 0 (silent) to 1 (loud), for the
/// pill's bouncing bars. The mic thread writes it, the pill reads it.
nonisolated final class MicLevel: @unchecked Sendable {
    static let shared = MicLevel()

    private let lock = NSLock()
    private var level: Float = 0
    private var updatedAt = Date.distantPast

    /// The current level. Fades to 0 when the mic stops sending audio.
    var value: Float {
        lock.lock(); defer { lock.unlock() }
        let age = Float(Date().timeIntervalSince(updatedAt))
        return age > 0.3 ? 0 : level
    }

    func measure(_ buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        // Root mean square: the usual way to measure loudness.
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
        let rms = (sum / Float(buffer.frameLength)).squareRoot()
        // Ears hear loudness on a log scale (decibels). Map roughly -50 dB
        // (room hum) to -12 dB (talking close to the mic) onto 0...1.
        let decibels = 20 * log10(max(rms, 0.000_01))
        let target = min(max((decibels + 50) / 38, 0), 1)

        lock.lock()
        // Jump up quickly, fall back slowly, so the bars feel smooth.
        level = target > level ? target : level * 0.8 + target * 0.2
        updatedAt = Date()
        lock.unlock()
    }
}

/// Converts audio chunks into the format the speech engine expects.
/// Only ever used from one audio thread, one chunk at a time.
nonisolated final class AudioChunkConverter: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let outputFormat: AVAudioFormat

    init?(from input: AVAudioFormat, to output: AVAudioFormat) {
        guard let converter = AVAudioConverter(from: input, to: output) else { return nil }
        self.converter = converter
        self.outputFormat = output
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if buffer.format == outputFormat { return buffer }
        let ratio = outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return nil }

        // The converter asks for input through this callback. Hand it this one
        // chunk, then say "no more for now" so it keeps state for the next chunk.
        nonisolated(unsafe) var handedOver = false
        nonisolated(unsafe) let input = buffer
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if handedOver {
                status.pointee = .noDataNow
                return nil
            }
            handedOver = true
            status.pointee = .haveData
            return input
        }
        guard error == nil, output.frameLength > 0 else { return nil }
        return output
    }
}
