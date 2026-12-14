import SwiftUI

/// The switch for the start, stop and error sounds.
struct DictationSoundsRow: View {
    @State private var isOn = DictationSounds.isEnabled

    var body: some View {
        SettingsDivider()
        SettingsRow("Sounds", detail: "A soft click when Ellie starts and stops listening, and a double knock if something goes wrong.") {
            Toggle("", isOn: $isOn).labelsHidden()
        }
        .onChange(of: isOn) { _, on in DictationSounds.isEnabled = on }
    }
}
