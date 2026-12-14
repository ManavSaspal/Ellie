import AppKit
import SwiftUI

/// The rows under the dictation key picker: a tip for the Fn key, and the
/// double-tap lock switch.
struct DictationKeyOptions: View {
    let key: DictationKey
    @State private var doubleTapLocks = DictationKeyMonitor.shared.doubleTapLocks

    var body: some View {
        if key == .fn {
            SettingsDivider()
            SettingsRow("Using the Fn key", detail: "In Keyboard settings, set \"Press 🌐 key to\" to Do Nothing, so macOS doesn't also open emoji or its own dictation.") {
                Button("Open Keyboard Settings", action: openKeyboardSettings)
            }
        }
        SettingsDivider()
        SettingsRow("Double-tap to lock", detail: "Double-tap the key to keep listening without holding it. Tap it once more to stop.") {
            Toggle("", isOn: $doubleTapLocks).labelsHidden()
        }
        .onChange(of: doubleTapLocks) { _, on in DictationKeyMonitor.shared.doubleTapLocks = on }
    }

    private func openKeyboardSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
