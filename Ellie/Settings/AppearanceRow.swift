import SwiftUI

/// The Appearance setting: System, Light or Dark. Lives in its own file
/// so SettingsView stays quick to compile.
struct AppearanceRow: View {
    @State private var appearance = AppAppearance.saved

    var body: some View {
        SettingsRow("Appearance", detail: "Light or dark for Ellie's windows. System follows your Mac.") {
            Picker("", selection: $appearance) {
                ForEach(AppAppearance.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .onChange(of: appearance) { _, value in AppAppearance.saved = value }
        SettingsDivider()
    }
}
