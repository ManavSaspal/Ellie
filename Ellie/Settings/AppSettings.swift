import Foundation
import ServiceManagement

/// Which Claude model writes meeting notes. Saved between launches.
enum NotesModel: String, CaseIterable, Identifiable {
    case sonnet, opus, haiku

    var id: String { rawValue }

    var name: String {
        switch self {
        case .sonnet: "Sonnet (balanced)"
        case .opus: "Opus (best, slower)"
        case .haiku: "Haiku (fastest)"
        }
    }

    static var saved: NotesModel {
        get { NotesModel(rawValue: UserDefaults.standard.string(forKey: "notesModel") ?? "") ?? .sonnet }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "notesModel") }
    }
}

/// Open Ellie automatically when you log in to your Mac. Uses Apple's
/// ServiceManagement, which adds Ellie to System Settings > General >
/// Login Items, where you can also turn it off.
enum LaunchAtLogin {
    static var isOn: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func set(_ on: Bool) throws {
        if on {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
