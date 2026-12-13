import AppKit
import ApplicationServices

/// The Accessibility permission lets Ellie see key presses (for the hotkey)
/// and, later, paste text into other apps. You grant it in
/// System Settings > Privacy & Security > Accessibility.
enum Accessibility {
    static var isGranted: Bool { AXIsProcessTrusted() }

    /// Shows the macOS "Ellie would like to control this computer" dialog
    /// if permission hasn't been granted. macOS only shows it once per app.
    static func askIfNeeded() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    /// Opens the Accessibility page in System Settings.
    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
