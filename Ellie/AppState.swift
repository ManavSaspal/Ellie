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
        Connectivity.start()
        pill = PillController()
        let keys = DictationKeyMonitor.shared
        keys.onHoldStart = { [weak self] in self?.startListening() }
        keys.onHoldEnd = { [weak self] in self?.stopListening() }
        startHotkey()
        Task { await prepare() }
        // Anything left waiting for the internet last time. A short pause
        // first, so macOS has said whether we're online.
        Task {
            try? await Task.sleep(for: .seconds(3))
            finishPendingWhenOnline()
        }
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
            if Connectivity.isOnline {
                dictation = .problem(error.localizedDescription)
            } else {
                // The speech model is downloaded once, and that needs internet. Try again when it's back.
                dictation = .problem("Ellie needs internet once to download the speech model. It'll finish as soon as you're back online.")
                Connectivity.whenOnline { [weak self] in Task { await self?.prepare() } }
            }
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
                // Saved straight away, before the AI step, so it's never lost.
                let saved = raw.isEmpty ? nil : DictationHistory.shared.add(original: raw, final: raw, app: chat?.name ?? appName)
                do {
                    if let chat, !raw.isEmpty {
                        try await deliverAsMessages(raw, to: chat, kind: kind, historyEntry: saved)
                    } else {
                        let text = raw.isEmpty ? "" : finishing(try await cleanUp(raw), for: kind)
                        dictation = .idle
                        if !text.isEmpty {
                            lastTranscript = text
                            DictationHistory.shared.update(saved, final: text)
                            await TextInserter.insert(text)
                        }
                    }
                } catch AIProviderError.offline {
                    // Offline: keep what you said and clean it up the usual way once the internet is back.
                    waitForInternet(raw, app: chat?.name ?? appName, kind: kind, asMessages: chat != nil, historyEntry: saved)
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
    private func deliverAsMessages(_ raw: String, to chat: (app: NSRunningApplication, name: String), kind: AppKind, historyEntry: DictationHistory.Entry.ID?) async throws {
        let messages = try await splitIntoMessages(raw).map { finishing($0, for: kind) }.filter { !$0.isEmpty }
        dictation = .idle
        guard !messages.isEmpty else { return }
        lastTranscript = messages.joined(separator: " ")
        DictationHistory.shared.update(historyEntry, final: messages.joined(separator: "\n"))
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
    /// (or if that fails) the quick local rules do it. Offline, it throws
    /// instead, so the dictation can wait for the internet.
    private func splitIntoMessages(_ raw: String) async throws -> [String] {
        let local = MessageChunking.split(cleanupLevel == .none ? raw : LocalCleanup.clean(raw))
        guard cleanupLevel.usesClaude else { return local }
        let clock = ContinuousClock()
        let started = clock.now
        do {
            let messages = try await AICleanup.cleanAndSplit(raw, with: aiProvider)
            lastAIDelay = clock.now - started
            aiProblem = nil
            return messages
        } catch AIProviderError.offline {
            throw AIProviderError.offline
        } catch {
            aiProblem = error.localizedDescription
            return local
        }
    }

    // MARK: Offline

    private var finishingPending = false
    private var pendingRetryScheduled = false

    /// Saves a dictation made offline, to be cleaned up once the internet is back.
    private func waitForInternet(_ raw: String, app: String?, kind: AppKind, asMessages: Bool, historyEntry: DictationHistory.Entry.ID?) {
        PendingDictations.shared.add(.init(date: .now, raw: raw, app: app, kind: kind.rawValue,
                                           asMessages: asMessages, historyEntry: historyEntry))
        dictation = .idle
        aiProblem = AIProviderError.offline.localizedDescription
        pill?.showNotice("You're offline. Saved, it'll finish when you're back online")
        finishPendingWhenOnline()
    }

    /// Runs the waiting dictations through cleanup as soon as there's internet.
    private func finishPendingWhenOnline(after delay: Duration = .zero) {
        guard !PendingDictations.shared.items.isEmpty, !pendingRetryScheduled else { return }
        pendingRetryScheduled = true
        Task {
            try? await Task.sleep(for: delay)
            Connectivity.whenOnline { [weak self] in
                self?.pendingRetryScheduled = false
                Task { await self?.finishPending() }
            }
        }
    }

    /// Cleans each waiting dictation the usual way, then copies it to the
    /// clipboard (it's been a while, so it's not typed into whatever you're
    /// doing now) and says so in the pill.
    private func finishPending() async {
        guard !finishingPending else { return }
        finishingPending = true
        defer { finishingPending = false }

        var done: [String] = []
        for item in PendingDictations.shared.items {
            let kind = AppKind(rawValue: item.kind) ?? .other
            let text: String
            do {
                if item.asMessages {
                    text = try await splitIntoMessages(item.raw).map { finishing($0, for: kind) }
                        .filter { !$0.isEmpty }.joined(separator: "\n")
                } else {
                    text = finishing(try await cleanUp(item.raw), for: kind)
                }
            } catch {
                // Offline again: leave the rest waiting and try once the internet is back.
                break
            }
            DictationHistory.shared.update(item.historyEntry, final: text)
            PendingDictations.shared.remove(item.id)
            if !text.isEmpty {
                TextInserter.copy(text)   // one at a time, so each also lands in clipboard history
                done.append(text)
            }
        }

        if let latest = done.last {
            lastTranscript = latest
            pill?.showNotice(done.count == 1
                             ? "Your dictation is ready. ⌘V to paste"
                             : "\(done.count) dictations ready. ⌘V pastes the latest", for: .seconds(5))
        }
        // Anything still waiting (we went offline again) gets another go later.
        finishPendingWhenOnline(after: .seconds(10))
    }

    // MARK: Cleanup

    /// Tidies by your cleanup level. At Medium, if Claude fails or is slow,
    /// the Light version is used instead so your words are never lost.
    /// Offline, it throws instead, so the dictation can wait for the internet.
    private func cleanUp(_ raw: String) async throws -> String {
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
            } catch AIProviderError.offline {
                throw AIProviderError.offline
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
