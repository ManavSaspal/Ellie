import AppKit
import CoreGraphics
import os

/// Key events Ellie acts on, for Console.app (filter by "Ellie"). Never which letters you type.
nonisolated private let keyLog = Logger(subsystem: "com.saathvika.Ellie", category: "keys")

/// The key you hold to dictate. Changeable in Settings.
enum DictationKey: String, CaseIterable, Identifiable, Sendable {
    case rightOption
    case rightCommand
    case fn

    var id: String { rawValue }

    var name: String {
        switch self {
        case .rightOption: "Right Option ⌥"
        case .rightCommand: "Right Command ⌘"
        case .fn: "Fn 🌐"
        }
    }

    /// For sentences: "Hold the right Option key".
    var shortName: String {
        switch self {
        case .rightOption: "right Option"
        case .rightCommand: "right Command"
        case .fn: "Fn"
        }
    }

    /// macOS's number for this physical key.
    nonisolated var keyCode: Int64 {
        switch self {
        case .rightOption: 61
        case .rightCommand: 54
        case .fn: 63
        }
    }

    /// The flag bit macOS sets while this key (the right one, not the left) is down.
    /// Fn has only one side, so this is simply its own flag.
    nonisolated var rightFlag: UInt64 {
        switch self {
        case .rightOption: 0x40
        case .rightCommand: 0x10
        case .fn: 0x800000
        }
    }

    /// The same flag for the left-hand twin of this key.
    nonisolated var leftFlag: UInt64 {
        switch self {
        case .rightOption: 0x20
        case .rightCommand: 0x08
        case .fn: 0
        }
    }

    /// The "either side" flag, for keyboards that don't say left or right.
    nonisolated var anySideFlag: CGEventFlags {
        switch self {
        case .rightOption: .maskAlternate
        case .rightCommand: .maskCommand
        case .fn: .maskSecondaryFn
        }
    }

    /// Saved between launches.
    nonisolated static var saved: DictationKey {
        get { DictationKey(rawValue: UserDefaults.standard.string(forKey: "dictationKey") ?? "") ?? .rightOption }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "dictationKey") }
    }
}

/// Watches the dictation key (right Option unless changed in Settings) so you
/// can hold it to dictate.
///
/// How it works: macOS lets an app install an "event tap", a hook that sees
/// keyboard events as they happen. Normal app shortcuts can't tell the left
/// Option key from the right one, but an event tap can. Ellie only looks at
/// the dictation key and passes every key through unchanged, so your typing
/// is never blocked or altered. The one exception: while you're dictating,
/// Esc cancels the dictation and isn't passed on.
///
/// macOS only allows event taps for apps you've granted Accessibility.
final class DictationKeyMonitor {
    static let shared = DictationKeyMonitor()

    /// Called when dictation should start: the key has been held long enough
    /// to count as a hold, or it was double-tapped to lock.
    var onHoldStart: (() -> Void)?
    /// Called when dictation should stop: the key was let go after a hold, or
    /// tapped again after a double-tap lock.
    var onHoldEnd: (() -> Void)?

    /// Called when Esc is pressed while dictating: throw this one away.
    var onCancel: (() -> Void)?

    /// True while dictation is locked on by a double tap.
    var isLocked: Bool { gestures.isLocked }

    /// Double-tap the key to keep listening without holding it. Saved between launches.
    var doubleTapLocks: Bool {
        get { gestures.doubleTapLocks }
        set {
            gestures.doubleTapLocks = newValue
            Self.savedDoubleTapLocks = newValue
        }
    }

    static var savedDoubleTapLocks: Bool {
        get { UserDefaults.standard.object(forKey: "doubleTapLocks") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "doubleTapLocks") }
    }

    private(set) var isRunning = false

    /// Which key to watch. Changing it takes effect right away.
    var key: DictationKey {
        get { Self.watchedKey }
        set {
            Self.watchedKey = newValue
            DictationKey.saved = newValue
        }
    }

    /// How long the key must stay down before it counts as a hold. Quick taps,
    /// and the key used with another key (like Option+E for é), are ignored.
    private let holdDelay: Duration = .milliseconds(200)

    private var gestures = KeyGestures(doubleTapLocks: DictationKeyMonitor.savedDoubleTapLocks)
    private var holdTimer: Task<Void, Never>?
    private let clock = ContinuousClock()
    private let started = ContinuousClock.now

    // Values the event tap reads on its own background thread.
    nonisolated(unsafe) static var watchedKey: DictationKey = .saved
    /// True while Ellie is listening or working on what you said, so Esc cancels it.
    nonisolated(unsafe) static var escapeCancels = false
    nonisolated(unsafe) static var tapPort: CFMachPort?

    private init() {}

    /// Installs the event tap. Returns false if macOS refuses, which means
    /// Accessibility hasn't been granted yet.
    @discardableResult
    func start() -> Bool {
        guard !isRunning else { return true }

        let events = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(events),
            callback: handleKeyEvent,
            userInfo: nil
        ) else {
            return false
        }
        Self.tapPort = port

        // The tap gets its own thread. If it ran on the main thread and the app
        // got busy for a moment, macOS would switch the tap off and key presses
        // would be missed.
        let thread = Thread {
            guard let port = DictationKeyMonitor.tapPort else { return }
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun()
        }
        thread.name = "Ellie dictation key"
        thread.qualityOfService = .userInteractive
        thread.start()

        isRunning = true
        return true
    }

    // MARK: Called on the main thread by the event tap

    fileprivate func keyChanged(down: Bool) {
        holdTimer?.cancel()
        let now = clock.now - started
        let event = down ? gestures.pressed(at: now) : gestures.released(at: now)
        keyLog.info("dictation key \(down ? "down" : "up"): \(String(describing: event)), locked: \(self.gestures.isLocked)")
        handle(event)
    }

    fileprivate func otherKeyPressed() {
        // Another key pressed before the hold kicked in: the key is being used
        // as a normal modifier (Option+E, Cmd+C), so this isn't dictation.
        if gestures.otherKeyPressed() { holdTimer?.cancel() }
    }

    /// Dictation was started without the key (Undo after Esc). One tap stops it.
    func lockOn() {
        holdTimer?.cancel()
        gestures.lockOn()
    }

    /// Dictation didn't start after all (no mic access, still getting ready).
    /// Forget the hold or double-tap, so the next press starts fresh instead
    /// of being taken as "stop".
    func dictationDidNotStart() {
        holdTimer?.cancel()
        gestures.cancel()
    }

    fileprivate func escapePressed() {
        keyLog.info("Esc: cancelling dictation")
        holdTimer?.cancel()
        gestures.cancel()
        onCancel?()
    }

    private func handle(_ event: KeyGestures.Event?) {
        switch event {
        case .startHoldTimer:
            holdTimer = Task { [weak self, holdDelay] in
                try? await Task.sleep(for: holdDelay)
                guard let self, !Task.isCancelled else { return }
                self.handle(self.gestures.holdTimerFired())
            }
        case .start: onHoldStart?()
        case .stop: onHoldEnd?()
        case nil: break
        }
    }
}

/// Runs on the event tap's background thread for every key event. It must be
/// quick, so it only checks what kind of event this is, hands anything
/// interesting to the main thread, and always lets the event through.
nonisolated private func handleKeyEvent(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    let key = DictationKeyMonitor.watchedKey
    let flags = event.flags.rawValue
    let keyIsDown = flags & key.rightFlag != 0

    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        keyLog.error("event tap was switched off by macOS (\(type.rawValue)); turning it back on")
        // macOS can switch a tap off if it ever runs slowly. Turn it back on.
        if let port = DictationKeyMonitor.tapPort {
            CGEvent.tapEnable(tap: port, enable: true)
        }

    case .flagsChanged:
        guard event.getIntegerValueField(.keyboardEventKeycode) == key.keyCode else { break }
        // Some keyboards don't report left vs right. Then fall back to "either side".
        let reportsSide = flags & (key.rightFlag | key.leftFlag) != 0
        let down = reportsSide ? keyIsDown : event.flags.contains(key.anySideFlag)
        DispatchQueue.main.async {
            MainActor.assumeIsolated { DictationKeyMonitor.shared.keyChanged(down: down) }
        }

    case .keyDown:
        if event.getIntegerValueField(.keyboardEventKeycode) == 53 {
            keyLog.info("Esc pressed, dictating: \(DictationKeyMonitor.escapeCancels)")
        }
        if DictationKeyMonitor.escapeCancels, event.getIntegerValueField(.keyboardEventKeycode) == 53 {
            DispatchQueue.main.async {
                MainActor.assumeIsolated { DictationKeyMonitor.shared.escapePressed() }
            }
            // Swallow this Esc, so it doesn't also close something in the app you're in.
            return nil
        }
        guard keyIsDown else { break }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { DictationKeyMonitor.shared.otherKeyPressed() }
        }

    default:
        break
    }
    return Unmanaged.passUnretained(event)
}
