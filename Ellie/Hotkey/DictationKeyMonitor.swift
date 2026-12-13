import AppKit
import CoreGraphics

/// The key you hold to dictate. Changeable in Settings.
enum DictationKey: String, CaseIterable, Identifiable, Sendable {
    case rightOption
    case rightCommand

    var id: String { rawValue }

    var name: String {
        switch self {
        case .rightOption: "Right Option ⌥"
        case .rightCommand: "Right Command ⌘"
        }
    }

    /// For sentences: "Hold the right Option key".
    var shortName: String {
        switch self {
        case .rightOption: "right Option"
        case .rightCommand: "right Command"
        }
    }

    /// macOS's number for this physical key.
    nonisolated var keyCode: Int64 {
        switch self {
        case .rightOption: 61
        case .rightCommand: 54
        }
    }

    /// The flag bit macOS sets while this key (the right one, not the left) is down.
    nonisolated var rightFlag: UInt64 {
        switch self {
        case .rightOption: 0x40
        case .rightCommand: 0x10
        }
    }

    /// The same flag for the left-hand twin of this key.
    nonisolated var leftFlag: UInt64 {
        switch self {
        case .rightOption: 0x20
        case .rightCommand: 0x08
        }
    }

    /// The "either side" flag, for keyboards that don't say left or right.
    nonisolated var anySideFlag: CGEventFlags {
        switch self {
        case .rightOption: .maskAlternate
        case .rightCommand: .maskCommand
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
/// is never blocked or altered.
///
/// macOS only allows event taps for apps you've granted Accessibility.
final class DictationKeyMonitor {
    static let shared = DictationKeyMonitor()

    /// Called when the key has been held long enough to count as a hold.
    var onHoldStart: (() -> Void)?
    /// Called when the key is released after a hold.
    var onHoldEnd: (() -> Void)?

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

    private var isDown = false
    private var isHolding = false
    private var usedWithAnotherKey = false
    private var holdTimer: Task<Void, Never>?

    // Values the event tap reads on its own background thread.
    nonisolated(unsafe) static var watchedKey: DictationKey = .saved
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
        if down {
            guard !isDown else { return }
            isDown = true
            usedWithAnotherKey = false
            holdTimer?.cancel()
            holdTimer = Task { [weak self, holdDelay] in
                try? await Task.sleep(for: holdDelay)
                guard let self, !Task.isCancelled, self.isDown, !self.usedWithAnotherKey else { return }
                self.isHolding = true
                self.onHoldStart?()
            }
        } else {
            guard isDown else { return }
            isDown = false
            holdTimer?.cancel()
            if isHolding {
                isHolding = false
                onHoldEnd?()
            }
        }
    }

    fileprivate func otherKeyPressed() {
        // Another key pressed before the hold kicked in: the key is being used
        // as a normal modifier (Option+E, Cmd+C), so this isn't dictation.
        guard isDown, !isHolding else { return }
        usedWithAnotherKey = true
        holdTimer?.cancel()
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
        guard keyIsDown else { break }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { DictationKeyMonitor.shared.otherKeyPressed() }
        }

    default:
        break
    }
    return Unmanaged.passUnretained(event)
}
