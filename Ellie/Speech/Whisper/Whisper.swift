import Foundation

/// Hinglish dictation: Hindi, English, or both mixed in one sentence.
///
/// English (the default) uses Apple's speech engine. Turning on Hinglish in
/// Languages switches dictation to Whisper (whisper.cpp with OpenAI's
/// Whisper models), which runs on this Mac like Apple's does. Meetings stay
/// on Apple's engine.
enum Hinglish {
    /// Whether you chose Hinglish in Languages. It only takes effect once the
    /// model is downloaded (see `isReady`).
    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: "hinglishEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "hinglishEnabled") }
    }

    /// True when dictation should use Whisper right now.
    static var isReady: Bool {
        isOn && WhisperModel.isDownloaded && WhisperCLI.findExecutable() != nil
    }
}

/// How Hinglish dictation is written out.
enum HinglishOutputStyle: String, CaseIterable, Identifiable {
    /// Hindi in English letters, the way people type on WhatsApp: "isko hum aise karte hain".
    case whatsAppRoman
    /// Hindi in Devanagari: "इसको हम ऐसे करते हैं".
    case devanagari
    /// Whatever Whisper wrote, mixed scripts and all.
    case asSpoken

    var id: String { rawValue }

    var name: String {
        switch self {
        case .whatsAppRoman: "WhatsApp Roman"
        case .devanagari: "Devanagari"
        case .asSpoken: "As spoken"
        }
    }

    var summary: String {
        switch self {
        case .whatsAppRoman: "Hindi in English letters, the way you'd type it on WhatsApp. At Medium cleanup, Claude polishes the spelling."
        case .devanagari: "Hindi in Devanagari script, English words as they are."
        case .asSpoken: "Exactly what Whisper wrote, in whichever script it picked."
        }
    }

    static var saved: HinglishOutputStyle {
        get { HinglishOutputStyle(rawValue: UserDefaults.standard.string(forKey: "hinglishOutputStyle") ?? "") ?? .whatsAppRoman }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "hinglishOutputStyle") }
    }
}

/// The Whisper program (whisper.cpp's `whisper-cli`), run as a helper process
/// the same way Claude Code is.
enum WhisperCLI {
    /// Nudges Whisper towards Hindi written in English letters, the way people
    /// actually type Hinglish.
    static let prompt = "Haan, kal ki meeting ke baare mein baat karte hain. Main office se nikal raha hoon, thoda late ho jaayega."

    /// Ellie's own copy (built by scripts/build-whisper.sh) comes first. A
    /// Homebrew install is the fallback, for builds made without it.
    static func findExecutable() -> URL? {
        let bundled = [
            Bundle.main.url(forResource: "whisper-cli", withExtension: nil, subdirectory: "Whisper"),
            Bundle.main.url(forResource: "whisper-cli", withExtension: nil),
        ].compactMap { $0?.path }
        let candidates = bundled + ["/opt/homebrew/bin/whisper-cli", "/usr/local/bin/whisper-cli"]
        return candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
            .map { URL(fileURLWithPath: $0) }
    }

    enum Problem: LocalizedError {
        case notInstalled, modelMissing, failed(String)

        var errorDescription: String? {
            switch self {
            case .notInstalled: "Whisper isn't included in this copy of Ellie."
            case .modelMissing: "The Hinglish model isn't downloaded. Add it in Settings > Languages."
            case .failed(let detail): "Whisper couldn't transcribe that: \(detail)"
            }
        }
    }

    static let threads = min(8, max(4, ProcessInfo.processInfo.activeProcessorCount - 2))

    /// Transcribes 16 kHz mono audio. Whisper's server, with the model
    /// already loaded, goes first; the audio stays in memory for it. If it
    /// isn't available, whisper-cli runs once instead: the audio is then
    /// written to a temporary file only because whisper-cli reads files, and
    /// deleted the moment Whisper is done, whatever happens.
    ///
    /// Both decode greedily (one candidate, no beam search): about as
    /// accurate for short dictations, and quicker.
    static func transcribe(samples: [Float], model: URL = WhisperModel.file,
                           executable: URL? = findExecutable(),
                           server: WhisperServer? = .shared) async throws -> String {
        guard let executable else { throw Problem.notInstalled }
        guard FileManager.default.fileExists(atPath: model.path) else { throw Problem.modelMissing }

        let audio = WAV.data(samples: samples)
        if let server, let text = await server.transcribe(wav: audio) { return tidy(text) }
        dictationLog.info("whisper: server unavailable, using whisper-cli")

        let wav = FileManager.default.temporaryDirectory
            .appendingPathComponent("ellie-\(UUID().uuidString).wav")
        try audio.write(to: wav, options: .atomic)
        defer { try? FileManager.default.removeItem(at: wav) }

        let result = try await ProcessRunner.run(
            executable,
            arguments: ["-m", model.path, "-f", wav.path, "-l", "hi", "-nt", "-np",
                        "-t", String(threads), "-bs", "1", "-bo", "1", "--prompt", prompt],
            input: "",
            workingDirectory: FileManager.default.temporaryDirectory,
            timeout: .seconds(180)
        )
        guard result.exitCode == 0 else {
            let detail = result.error.split(separator: "\n").last.map(String.init) ?? "exit code \(result.exitCode)"
            throw Problem.failed(detail)
        }
        return tidy(result.output)
    }

    /// One line per segment becomes one paragraph. Markers Whisper adds for
    /// silence or music ("[BLANK_AUDIO]", "[संगीत]") go.
    static func tidy(_ output: String) -> String {
        output.replacingOccurrences(of: #"\[[^\]]*\]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whisper makes up words when it hears silence ("Thank you."), so quiet
    /// or very short recordings are skipped instead.
    static func hasSpeech(_ samples: [Float]) -> Bool {
        guard samples.count >= 16_000 / 4 else { return false }   // under a quarter of a second
        let loudest = samples.reduce(Float(0)) { max($0, abs($1)) }
        return loudest > 0.003   // about -50 dB
    }
}

/// A minimal WAV file: 16-bit, mono, 16 kHz, which is what Whisper wants.
enum WAV {
    static let sampleRate = 16_000

    static func data(samples: [Float]) -> Data {
        var data = Data(capacity: 44 + samples.count * 2)
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let byteCount = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); append(36 + byteCount)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); append(UInt32(16))
        append(UInt16(1)); append(UInt16(1))                       // PCM, mono
        append(UInt32(sampleRate)); append(UInt32(sampleRate * 2)) // sample rate, bytes per second
        append(UInt16(2)); append(UInt16(16))                      // block size, bits per sample
        data.append(contentsOf: Array("data".utf8)); append(byteCount)
        let pcm = samples.map { Int16(max(-1, min(1, $0)) * Float(Int16.max)).littleEndian }
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}
