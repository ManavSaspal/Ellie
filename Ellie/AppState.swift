import AppKit
import AVFoundation
import Observation
import os

/// What happens to each dictation, for Console.app (filter by "Ellie").
/// Only steps and lengths, never your words.
let dictationLog = Logger(subsystem: "com.saathvika.Ellie", category: "dictation")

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
        didSet {
            pill?.update(for: dictation)
            DictationKeyMonitor.escapeCancels = dictation == .listening || dictation == .transcribing
        }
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
    private var session: (any SpeechSession)?
    private var sessionStart: Task<Void, Error>?
    private var hotkeyRetry: Task<Void, Never>?
    /// Each dictation gets a number, so a slow one you've moved on from
    /// can't get in the way of the next one.
    private var generation = 0
    /// Dictations you cancelled with Esc: copied, not typed, when they finish.
    private var discarded: Set<Int> = []
    /// Dictations Ellie stopped waiting for (Esc, or they took too long).
    /// They keep going in the background and are copied when they finish.
    private var letGo: Set<Int> = []
    /// Stops waiting on a dictation that's taking far too long.
    private var watchdog: Task<Void, Never>?
    /// Longer than the slowest normal case (Claude cleanup's 15 second limit).
    private let longestWait: Duration = .seconds(25)
    /// Results of dictations that finished while you were busy with a newer
    /// one. They're copied, with a nudge, once you're done.
    @ObservationIgnored private var lateResults: [String] = []
    /// Words from a cancelled dictation that Undo picked back up: they go in
    /// front of what you say next.
    @ObservationIgnored private var carriedOver: [Int: String] = [:]

    /// How many dictations are finishing in the background (after Esc, or
    /// because a newer one started).
    var finishingInBackground: Int { letGo.count }
    /// How many dictations are waiting for the internet.
    var waitingForInternet = PendingDictations.shared.items.count
    /// Shown in the menu bar icon and the menu.
    var isWorkingInBackground: Bool { finishingInBackground > 0 || waitingForInternet > 0 }
    @ObservationIgnored private var pill: PillController?

    init() {
        Connectivity.start()
        pill = PillController()
        let keys = DictationKeyMonitor.shared
        keys.onHoldStart = { [weak self] in self?.startListening() }
        keys.onHoldEnd = { [weak self] in self?.stopListening() }
        keys.onCancel = { [weak self] in self?.cancelDictation() }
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
        guard let speechLocale else {
            DictationKeyMonitor.shared.dictationDidNotStart()
            return
        }
        if session != nil {
            // Still working on the last one. Let it finish in the background
            // (it's copied with a nudge when done) and start this one now.
            guard dictation == .transcribing else { return }
            stopWaiting(for: generation, saying: nil)
        }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            DictationKeyMonitor.shared.dictationDidNotStart()
            dictation = .problem("Ellie needs microphone access. Turn it on in System Settings > Privacy & Security > Microphone.")
            DictationSounds.play(.error)
            return
        }
        // Hinglish dictation uses Whisper; English uses Apple's engine.
        let session: any SpeechSession = Hinglish.isReady ? WhisperSession() : DictationSession()
        self.session = session
        generation += 1
        dictationLog.info("dictation \(self.generation): listening")
        dictation = .listening
        DictationSounds.play(.start)
        sessionStart = Task { try await session.start(locale: speechLocale) }
    }

    /// Esc while dictating. Your words are still transcribed, but copied to
    /// the clipboard and kept in history instead of typed, so an accidental
    /// Esc loses nothing: ⌘V brings them back.
    private func cancelDictation() {
        let number = generation
        guard session != nil, !discarded.contains(number) else { return }
        discarded.insert(number)
        DictationSounds.play(.error)
        dictationLog.info("dictation \(number): cancelled with Esc while \(String(describing: self.dictation))")
        switch dictation {
        case .listening:
            stopListening(playSound: false)
        case .transcribing:
            // Don't keep you waiting on it. If your words come through, they're copied.
            stopWaiting(for: number, saying: "Cancelled")
        default:
            break
        }
    }

    /// Stops waiting on a dictation: the pill goes away and you can dictate
    /// again right away. The dictation carries on in the background and is
    /// copied, with a nudge, if it finishes.
    private func stopWaiting(for number: Int, saying message: String?) {
        guard number == generation, session != nil, !letGo.contains(number) else { return }
        letGo.insert(number)
        dictationLog.notice("dictation \(number): finishing in the background (\(message ?? "new dictation started", privacy: .public))")
        watchdog?.cancel()
        session = nil
        sessionStart = nil
        dictation = .idle
        if let message { pill?.showNotice(message) }
    }

    private var isBusy: Bool { dictation == .listening || dictation == .transcribing }

    /// Copies what finished while you were busy, now that you're not.
    private func deliverLateResults() {
        guard !isBusy, let latest = lateResults.last else { return }
        let count = lateResults.count
        lateResults.forEach { TextInserter.copy($0) }   // one at a time, so each lands in clipboard history
        lateResults = []
        lastTranscript = latest
        pill?.showNotice(count == 1 ? "Your earlier dictation is ready. ⌘V to paste"
                                    : "\(count) earlier dictations ready. ⌘V pastes the latest")
    }

    /// Undo after Esc: start listening again, locked on, keeping what you'd
    /// already said. Tap the key to finish, and it's all typed together.
    private func resume(after earlier: String) {
        guard !isBusy else { return }
        startListening()
        guard dictation == .listening else { return }
        carriedOver[generation] = earlier
        DictationKeyMonitor.shared.lockOn()
        dictationLog.info("dictation \(self.generation): picked up again after Undo")
    }

    /// True while this dictation is still the one the pill is showing.
    private func isCurrent(_ number: Int) -> Bool {
        number == generation && !letGo.contains(number)
    }

    private func stopListening(playSound: Bool = true) {
        guard let session, let sessionStart else { return }
        let number = generation
        dictation = .transcribing
        dictationLog.info("dictation \(number): stopped listening, transcribing")
        if playSound { DictationSounds.play(.stop) }
        watchdog?.cancel()
        watchdog = Task { [weak self, longestWait] in
            try? await Task.sleep(for: longestWait)
            guard !Task.isCancelled else { return }
            self?.stopWaiting(for: number, saying: "This is taking a while. It'll be copied when it's ready")
        }
        // Whisper's text gets its own cleanup (Hinglish), never the English one.
        let hinglish = (session as? WhisperSession)?.outputStyle
        Task {
            do {
                // If you let go very quickly, the mic may still be starting.
                try await sessionStart.value
                // Note the app you're dictating into now, before anything else can change it.
                let chat = MessageChunking.isEnabled ? MessageChunking.frontmostChatApp() : nil
                let kind = AppKind.frontmost()
                let appName = NSWorkspace.shared.frontmostApplication?.localizedName
                let target = NSWorkspace.shared.frontmostApplication?.processIdentifier
                let heard = try await session.finish()
                // After Undo, the words from before you pressed Esc come first.
                let raw = [carriedOver.removeValue(forKey: number), heard]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
                dictationLog.info("dictation \(number): transcribed \(raw.count) characters")
                // Saved straight away, before the AI step, so it's never lost.
                let saved = raw.isEmpty ? nil : DictationHistory.shared.add(original: raw, final: raw, app: chat?.name ?? appName)
                do {
                    if raw.isEmpty {
                        if isCurrent(number) {
                            dictation = .idle
                            if discarded.contains(number) { pill?.showNotice("Cancelled") }
                        }
                    } else if discarded.contains(number) {
                        // Esc: skip the AI step, keep exactly what you said.
                        keepForLater(raw, because: .discarded, number: number)
                    } else if let chat {
                        try await deliverAsMessages(raw, to: chat, kind: kind, historyEntry: saved, number: number, hinglish: hinglish)
                    } else {
                        let cleaned = if let hinglish { await cleanUpHinglish(raw, style: hinglish) } else { try await cleanUp(raw) }
                        let text = finishing(cleaned, for: kind)
                        dictationLog.info("dictation \(number): cleaned up")
                        lastTranscript = text
                        DictationHistory.shared.update(saved, final: text)
                        if let reason = reasonNotToType(into: target, number: number) {
                            keepForLater(text, because: reason, number: number)
                        } else {
                            dictation = .idle
                            dictationLog.info("dictation \(number): typing it")
                            await TextInserter.insert(text)
                        }
                    }
                } catch AIProviderError.offline {
                    if discarded.contains(number) {
                        keepForLater(raw, because: .discarded, number: number)
                    } else {
                        // Offline: keep what you said and clean it up the usual way once the internet is back.
                        waitForInternet(raw, app: chat?.name ?? appName, kind: kind, asMessages: chat != nil, historyEntry: saved)
                    }
                }
            } catch {
                dictationLog.error("dictation \(number): failed: \(error.localizedDescription, privacy: .public)")
                await session.cancel()
                if isCurrent(number) {
                    dictation = .problem(error.localizedDescription)
                    DictationSounds.play(.error)
                }
            }
            if isCurrent(number) {
                self.session = nil
                self.sessionStart = nil
                watchdog?.cancel()
            }
            discarded.remove(number)
            letGo.remove(number)
            dictationLog.info("dictation \(number): done")
            deliverLateResults()
        }
    }

    // MARK: When Ellie can't type it

    enum KeptReason {
        case discarded, noTextBox, switchedApps, ready

        var message: String {
            switch self {
            case .discarded: "Transcript cancelled"
            case .noTextBox: "No text box. Copied, ⌘V to paste"
            case .switchedApps: "You switched apps. Copied, ⌘V to paste"
            case .ready: "Your dictation is ready. ⌘V to paste"
            }
        }
    }

    /// Why the text shouldn't be typed right now, if there's a reason.
    private func reasonNotToType(into target: pid_t?, number: Int) -> KeptReason? {
        if discarded.contains(number) { return .discarded }
        // Ellie stopped waiting for it and you've moved on: don't type it into whatever you're doing now.
        if !isCurrent(number) { return .ready }
        // The AI step can take a few seconds. If you've moved to another app
        // meanwhile, don't type into whatever you're doing there now.
        if let target, NSWorkspace.shared.frontmostApplication?.processIdentifier != target { return .switchedApps }
        if TextInserter.focusAcceptsText() == false { return .noTextBox }
        return nil
    }

    /// Puts the text on the clipboard instead of typing it, and says so in the
    /// pill. It's in your dictation history too.
    private func keepForLater(_ text: String, because reason: KeptReason, number: Int) {
        dictationLog.info("dictation \(number): copied instead of typed (\(String(describing: reason), privacy: .public))")
        if isCurrent(number) {
            dictation = .idle
        } else if reason == .discarded {
            // You cancelled it and moved on. It's in your history; no need to interrupt.
            return
        } else if isBusy {
            // You're on the next dictation already. Don't touch the clipboard
            // mid-dictation: copy it with a nudge once you're done.
            lateResults.append(text)
            return
        }
        if reason == .discarded {
            // Like Wispr: a few seconds to change your mind. Undo picks the
            // recording back up where you left off. Nothing goes on the clipboard.
            pill?.showNotice(reason.message, action: ("Undo", { [weak self] in self?.resume(after: text) }),
                             for: .seconds(5))
            return
        }
        // Ellie couldn't type it: copy it and say so.
        lastTranscript = text
        TextInserter.copy(text)
        // A late arrival is good news, not an error.
        if reason != .ready { DictationSounds.play(.error) }
        pill?.showNotice(reason.message)
    }

    // MARK: Split into messages

    /// In a chat app with "Split into messages" on: one dictation becomes
    /// several messages, shown in the preview card (or sent straight away).
    private func deliverAsMessages(_ raw: String, to chat: (app: NSRunningApplication, name: String), kind: AppKind, historyEntry: DictationHistory.Entry.ID?, number: Int, hinglish: HinglishOutputStyle? = nil) async throws {
        let parts = if let hinglish { MessageChunking.split(await cleanUpHinglish(raw, style: hinglish)) } else { try await splitIntoMessages(raw) }
        let messages = parts.map { finishing($0, for: kind) }.filter { !$0.isEmpty }
        guard !messages.isEmpty else {
            if isCurrent(number) { dictation = .idle }
            return
        }
        lastTranscript = messages.joined(separator: " ")
        DictationHistory.shared.update(historyEntry, final: messages.joined(separator: "\n"))
        if !(messages.count > 1 && MessageChunking.previewFirst),
           let reason = reasonNotToType(into: chat.app.processIdentifier, number: number) {
            keepForLater(messages.joined(separator: "\n"), because: reason, number: number)
            return
        }
        dictation = .idle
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
        dictationLog.info("offline: saved a dictation to finish later")
        waitingForInternet = PendingDictations.shared.items.count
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
            waitingForInternet = PendingDictations.shared.items.count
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
