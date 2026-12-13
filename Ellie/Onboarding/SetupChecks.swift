import AVFoundation
import Foundation
import Speech

/// Whether first-run setup has been finished. Until it is, Ellie doesn't pop
/// up any permission prompts on its own: onboarding asks for each one with
/// an explanation first.
enum Onboarding {
    private static let key = "onboardingDone"
    static var isDone: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// Live checks for everything Ellie needs, used by onboarding.
enum SetupChecks {
    enum ClaudeStatus: Equatable {
        case checking
        case notInstalled
        case loggedOut
        case ready
    }

    static var micAllowed: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    static var micDenied: Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        return status == .denied || status == .restricted
    }

    static func askForMic() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// Is Claude Code installed, and logged in? `claude auth status` answers
    /// instantly from the saved login, without sending anything to Claude.
    static func claudeStatus() async -> ClaudeStatus {
        guard let claude = ClaudeCodeProvider.findExecutable() else { return .notInstalled }
        guard let result = try? await ProcessRunner.run(
            claude, arguments: ["auth", "status"], input: "",
            workingDirectory: FileManager.default.temporaryDirectory, timeout: .seconds(10)
        ) else { return .loggedOut }
        struct Status: Decodable { let loggedIn: Bool }
        let loggedIn = (try? JSONDecoder().decode(Status.self, from: Data(result.output.utf8)))?.loggedIn ?? false
        return loggedIn ? .ready : .loggedOut
    }

    /// The official one-line installer, for friends to paste into Terminal.
    static let claudeInstallCommand = "curl -fsSL https://claude.ai/install.sh | bash"

    /// macOS asks for "System Audio Recording" the first time Ellie listens
    /// to call audio. This listens for a moment so the question comes up
    /// during setup instead of in the middle of someone's first meeting.
    static func askForCallAudio() async {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1) else { return }
        // Nobody reads this audio: it's thrown away. The point is only the prompt.
        let (_, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let source = SystemAudioSource()
        try? source.start(format: format, into: input)
        try? await Task.sleep(for: .seconds(2))
        source.stop()
        input.finish()
    }
}
