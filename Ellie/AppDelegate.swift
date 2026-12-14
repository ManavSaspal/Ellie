import AppKit
import os

private let windowLog = Logger(subsystem: "com.saathvika.Ellie", category: "window")

/// Opens Ellie's window when you open Ellie yourself: from Spotlight,
/// Launchpad, Finder or the Dock, whether it's already running or not.
/// Starting at login stays quiet, with just the menu bar icon.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// SwiftUI's openWindow only exists inside a view, so the menu bar icon
    /// hands it over once it's on screen (see MenuBarLabel).
    private static var openMainWindow: (() -> Void)?
    private static var openWhenReady = false

    static func registerMainWindowOpener(_ open: @escaping () -> Void) {
        windowLog.info("main window opener ready, pending: \(openWhenReady)")
        openMainWindow = open
        if openWhenReady {
            openWhenReady = false
            open()
        }
    }

    private static func showMainWindow() {
        windowLog.info("show main window, opener ready: \(openMainWindow != nil)")
        if let openMainWindow {
            openMainWindow()
        } else {
            openWhenReady = true   // the menu bar icon isn't up yet: open it as soon as it is
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        windowLog.info("launched, at login: \(Self.launchedAtLogin), setup done: \(Onboarding.isDone)")
        // First run shows the setup window instead.
        guard Onboarding.isDone, !Self.launchedAtLogin else { return }
        Self.showMainWindow()
    }

    /// Opening Ellie again while it's running (Spotlight, Finder, the Dock).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Self.showMainWindow()
        return false
    }

    /// True when macOS started Ellie as a login item.
    private static let launchedAtLogin: Bool = {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == kAEOpenApplication
            && event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }()
}
