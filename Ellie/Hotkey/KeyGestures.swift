import Foundation

/// The rules that turn presses of the dictation key into "start" and "stop".
///
/// - Hold the key: dictation starts once it's been down a moment, and stops
///   when you let go.
/// - Double-tap the key: dictation starts and stays on (locked), so you can
///   talk without holding anything. Tap the key once more to stop.
///
/// It has no timers or event taps of its own, only the rules, so it's easy to
/// follow and to test. `DictationKeyMonitor` feeds it the key events and runs
/// the hold timer when asked.
nonisolated struct KeyGestures: Sendable {
    enum Event: Equatable, Sendable {
        /// Start the short hold timer; call `holdTimerFired()` when it ends.
        case startHoldTimer
        /// Start dictating.
        case start
        /// Stop dictating.
        case stop
    }

    /// Whether a double tap locks dictation on.
    var doubleTapLocks: Bool
    /// The longest gap between the first tap's release and the second press.
    var doubleTapWindow: Duration = .milliseconds(350)

    private(set) var isLocked = false
    private var isDown = false
    private var isHolding = false
    private var usedWithAnotherKey = false
    /// The press that started or ended a lock has its release ignored.
    private var ignoreNextRelease = false
    /// When the last quick tap was released, if it might be the first of a double tap.
    private var lastTapReleased: Duration?

    init(doubleTapLocks: Bool = true) {
        self.doubleTapLocks = doubleTapLocks
    }

    /// The key went down. `now` is any steadily increasing time.
    mutating func pressed(at now: Duration) -> Event? {
        guard !isDown else { return nil }
        isDown = true
        usedWithAnotherKey = false

        if isLocked {
            // Locked: one tap stops it.
            isLocked = false
            ignoreNextRelease = true
            lastTapReleased = nil
            return .stop
        }
        if doubleTapLocks, let last = lastTapReleased, now - last <= doubleTapWindow {
            // Second tap of a double tap: lock on.
            isLocked = true
            ignoreNextRelease = true
            lastTapReleased = nil
            return .start
        }
        return .startHoldTimer
    }

    /// The hold timer ran out with the key still down.
    mutating func holdTimerFired() -> Event? {
        guard isDown, !isHolding, !isLocked, !ignoreNextRelease, !usedWithAnotherKey else { return nil }
        isHolding = true
        lastTapReleased = nil
        return .start
    }

    /// The key came up.
    mutating func released(at now: Duration) -> Event? {
        guard isDown else { return nil }
        isDown = false
        if ignoreNextRelease {
            ignoreNextRelease = false
            return nil
        }
        if isHolding {
            isHolding = false
            return .stop
        }
        // A quick tap on its own: remember it, it may be the first of a double tap.
        lastTapReleased = usedWithAnotherKey ? nil : now
        return nil
    }

    /// Dictation was turned on without the key (Undo after Esc): treat it as
    /// locked, so one tap stops it.
    mutating func lockOn() {
        isLocked = true
        isHolding = false
        lastTapReleased = nil
    }

    /// Dictation was cancelled (Esc). Forget any hold or lock; if the key is
    /// still held, its release does nothing.
    mutating func cancel() {
        isLocked = false
        isHolding = false
        lastTapReleased = nil
        if isDown { ignoreNextRelease = true }
    }

    /// Another key was pressed while the dictation key was down. Returns true
    /// if that means the key is a normal modifier here (Option+E, Cmd+C), so
    /// the hold timer should be cancelled.
    mutating func otherKeyPressed() -> Bool {
        guard isDown, !isHolding, !ignoreNextRelease else { return false }
        usedWithAnotherKey = true
        lastTapReleased = nil
        return true
    }
}
