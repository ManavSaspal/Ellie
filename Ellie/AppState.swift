import AppKit
import AVFoundation
import Observation

/// The app's shared state. SwiftUI views read from it and redraw
/// automatically when it changes (that's what `@Observable` does).
@Observable
final class AppState {
    enum Dictation: Equatable {
        case preparing          // getting the speech model ready
        case idle
        case listening
        case transcribing
        case problem(String)
    }

    var dictation: Dictation = .preparing {
        didSet { pill?.update(for: dictation) }
    }
    /// True once the dictation key monitor is running.
    var hotkeyReady = false
    /// The most recent thing you said, shown in the menu for now.
    var lastTranscript = ""

    /// How much dictation is tidied: None, Light (on your Mac) or Medium (Claude).
    var cleanupLevel: CleanupLevel = .saved {
        didSet { CleanupLevel.saved = cleanupLevel }
    }
    /// The older on/off switch, kept so the menu toggle still works: on means Medium.
    var aiCleanupEnabled: Bool {
        get { cleanupLevel.usesClaude }
        set { cleanupLevel = newValue ? .medium : .light }
    }
    /// How long the last AI cleanup took, so we can judge whether it's too slow.
    var lastAIDelay: Duration?
    /// Why the last AI cleanup didn't work, if it didn't.
    var aiProblem: String?
    @ObservationIgnored let aiProvider: AIProvider = ClaudeCodeProvider()
    @ObservationIgnored private let messagePreview = MessagePreview()

    private var speechLocale: Locale?
    private var session: DictationSession?
    private var sessionStart: Task<Void, Error>?
    private var hotkeyRetry: Task<Void, Never>?
    @ObservationIgnored private var pill: PillController?

    init() {
        pill = PillController()
        let keys = DictationKeyMonitor.shared
        keys.onHoldStart = { [weak self] in self?.startListening() }
        keys.onHoldEnd = { [weak self] in self?.stopListening() }
        startHotkey()
        Task { await prepare() }
    }

    // MARK: Setup

    private func startHotkey() {
        if DictationKeyMonitor.shared.start() {
            hotkeyReady = true
            return
        }
        // No Accessibility permission yet. Keep checking every couple of
        // seconds so the hotkey starts working as soon as it's granted. Before
        // setup is done, onboarding asks (with an explanation) instead of us.
        if Onboarding.isDone { Accessibility.askIfNeeded() }
        hotkeyRetry = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                if DictationKeyMonitor.shared.start() {
                    self?.hotkeyReady = true
                    return
                }
            }
        }
    }

    /// Asks for the mic and makes sure the speech model is downloaded.
    private func prepare() async {
        if Onboarding.isDone { _ = await AVCaptureDevice.requestAccess(for: .audio) }
        do {
            let locale = try await SpeechModel.locale()
            try await SpeechModel.installIfNeeded(for: locale)
            speechLocale = locale
            dictation = .idle
        } catch {
            dictation = .problem(error.localizedDescription)
        }
    }

    // MARK: Dictation

    private func startListening() {
        guard let speechLocale, session == nil else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            dictation = .problem("Ellie needs microphone access. Turn it on in System Settings > Privacy & Security > Microphone.")
            DictationSounds.play(.error)
            return
        }
        let session = DictationSession()
        self.session = session
        dictation = .listening
        DictationSounds.play(.start)
        sessionStart = Task { try await session.start(locale: speechLocale) }
    }

    private func stopListening() {
        guard let session, let sessionStart else { return }
        dictation = .transcribing
        DictationSounds.play(.stop)
        Task {
            do {
                // If you let go very quickly, the mic may still be starting.
                try await sessionStart.value
                // Note the app you're dictating into now, before anything else can change it.
                let chat = MessageChunking.isEnabled ? MessageChunking.frontmostChatApp() : nil
                let kind = AppKind.frontmost()
                let appName = NSWorkspace.shared.frontmostApplication?.localizedName
                let raw = try await session.finish()
                if let chat, !raw.isEmpty {
                    await deliverAsMessages(raw, to: chat, kind: kind)
                } else {
                    let text = raw.isEmpty ? "" : finishing(await cleanUp(raw), for: kind)
                    dictation = .idle
                    if !text.isEmpty {
                        lastTranscript = text
                        DictationHistory.shared.add(original: raw, final: text, app: appName)
                        await TextInserter.insert(text)
                    }
                }
            } catch {
                await session.cancel()
                dictation = .problem(error.localizedDescription)
                DictationSounds.play(.error)
            }
            self.session = nil
            self.sessionStart = nil
        }
    }

    // MARK: Split into messages

    /// In a chat app with "Split into messages" on: one dictation becomes
    /// several messages, shown in the preview card (or sent straight away).
    private func deliverAsMessages(_ raw: String, to chat: (app: NSRunningApplication, name: String), kind: AppKind) async {
        let messages = await splitIntoMessages(raw).map { finishing($0, for: kind) }.filter { !$0.isEmpty }
        dictation = .idle
        guard !messages.isEmpty else { return }
        lastTranscript = messages.joined(separator: " ")
        DictationHistory.shared.add(original: raw, final: messages.joined(separator: "\n"), app: chat.name)
        if messages.count == 1 {
            // One message: paste it like normal dictation and let you press Return.
            await TextInserter.insert(messages[0])
        } else if MessageChunking.previewFirst {
            messagePreview.show(messages: messages, appName: chat.name, target: chat.app)
        } else {
            await TextInserter.sendMessages(messages)
        }
    }

    /// At Medium, Claude cleans and splits by meaning in one go. Otherwise
    /// (or if that fails) the quick local rules do it.
    private func splitIntoMessages(_ raw: String) async -> [String] {
        let local = MessageChunking.split(cleanupLevel == .none ? raw : LocalCleanup.clean(raw))
        guard cleanupLevel.usesClaude else { return local }
        let clock = ContinuousClock()
        let started = clock.now
        do {
            let messages = try await AICleanup.cleanAndSplit(raw, with: aiProvider)
            lastAIDelay = clock.now - started
            aiProblem = nil
            return messages
        } catch {
            aiProblem = error.localizedDescription
            return local
        }
    }

    // MARK: Cleanup

    /// Tidies by your cleanup level. At Medium, if Claude fails or is slow,
    /// the Light version is used instead so your words are never lost.
    private func cleanUp(_ raw: String) async -> String {
        switch cleanupLevel {
        case .none:
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        case .light:
            return LocalCleanup.clean(raw)
        case .medium:
            let clock = ContinuousClock()
            let started = clock.now
            do {
                let cleaned = try await AICleanup.clean(raw, with: aiProvider)
                lastAIDelay = clock.now - started
                aiProblem = nil
                return cleaned
            } catch {
                aiProblem = error.localizedDescription
                return LocalCleanup.clean(raw)
            }
        }
    }

    /// The last touches, instant and on your Mac: your dictionary's
    /// spellings and replacements, then the style for this kind of app.
    private func finishing(_ text: String, for kind: AppKind) -> String {
        let spelled = PersonalDictionary.apply(to: text)
        return cleanupLevel == .none ? spelled : kind.style.apply(to: spelled, in: kind)
    }
}
