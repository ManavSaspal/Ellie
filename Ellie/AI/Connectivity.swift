import Foundation
import Network

/// Knows whether this Mac is online, so Ellie can skip the AI step straight
/// away when it isn't. Without this, Claude Code keeps retrying for a long
/// time with no connection, and dictation would sit waiting for it.
///
/// Speech is transcribed on this Mac, so dictation and meeting transcripts
/// work fine offline. Only the AI polish and meeting notes need internet.
enum Connectivity {
    /// True until macOS says otherwise.
    private(set) static var isOnline = true
    private static var monitor: NWPathMonitor?
    private static var waitingForConnection: [() -> Void] = []

    /// Starts watching. Safe to call more than once.
    static func start() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = pathChanged
        monitor.start(queue: DispatchQueue(label: "Ellie connectivity"))
        self.monitor = monitor
    }

    /// Runs `action` once the Mac is back online (right away if it already is).
    static func whenOnline(_ action: @escaping () -> Void) {
        if isOnline { action() } else { waitingForConnection.append(action) }
    }

    /// Runs on the monitor's own queue, so it only hands the news to the main thread.
    nonisolated private static func pathChanged(_ path: NWPath) {
        let online = path.status == .satisfied
        DispatchQueue.main.async {
            MainActor.assumeIsolated { update(online: online) }
        }
    }

    private static func update(online: Bool) {
        isOnline = online
        guard online else { return }
        let actions = waitingForConnection
        waitingForConnection = []
        actions.forEach { $0() }
    }
}
