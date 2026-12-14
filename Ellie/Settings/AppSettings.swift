import AppKit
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

/// Light or dark for Ellie's own windows, whatever macOS is set to. System
/// follows macOS. The pill and meeting widget stay ink-dark either way, and
/// the menu bar icon follows the menu bar.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var name: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    static var saved: AppAppearance {
        get { AppAppearance(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") ?? .system }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "appearance")
            newValue.apply()
        }
    }

    /// Every window that hasn't picked its own appearance inherits this one,
    /// so setting it once covers the main window, Settings, onboarding and the panels.
    func apply() {
        NSApplication.shared.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
