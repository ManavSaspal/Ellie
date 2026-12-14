import SwiftUI

/// The "Updates" row in Settings > General.
struct UpdatesRow: View {
    private var updater = Updater.shared

    var body: some View {
        SettingsRow("Updates", detail: detail) {
            switch updater.state {
            case .checking, .installing:
                ProgressView().controlSize(.small)
            case .available(let release):
                Button("Update now") { Task { await updater.install(release) } }
                    .buttonStyle(.ellieSecondary)
            default:
                Button("Check for updates") { Task { await updater.check() } }
                    .buttonStyle(.ellieSecondary)
            }
        }
    }

    private var detail: String {
        switch updater.state {
        case .idle: installed
        case .checking: "Checking…"
        case .upToDate: "You're up to date. \(installed)"
        case .available: "A new Ellie is ready. It quits, updates and opens again in a few seconds."
        case .installing: "Downloading the new Ellie…"
        case .failed(let message): message
        }
    }

    private var installed: String {
        if let date = Updater.installedDescription { "This Ellie was built \(date)." }
        else { "Get the newest Ellie from GitHub." }
    }
}

/// The update items in the menu bar menu.
struct UpdateMenuItems: View {
    private var updater = Updater.shared

    var body: some View {
        switch updater.state {
        case .available(let release):
            Button("Update Ellie Now") { Task { await updater.install(release, showAlert: true) } }
        case .checking:
            Text("Checking for updates…")
        case .installing:
            Text("Updating Ellie…")
        case .failed(let message):
            Text(message)
            Button("Check for Updates…") { Task { await updater.check(showAlert: true) } }
        default:
            Button("Check for Updates…") { Task { await updater.check(showAlert: true) } }
        }
    }
}
