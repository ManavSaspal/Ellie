import SwiftUI

// The entry point of the app. `@main` tells Swift to start here.
//
// Ellie has two "scenes": the menu bar icon with its menu, and the main
// window for meetings. The Dock icon is hidden by the `LSUIElement` setting,
// and only appears while the main window is open.
@main
struct EllieApp: App {
    @State private var appState: AppState
    @State private var meetings: MeetingStore
    @State private var calls: CallWatcher

    init() {
        #if DEBUG
        // Developer tool: render screens to images and quit (see Snapshots.swift).
        if Snapshots.runIfRequested() { exit(0) }
        #endif
        AppAppearance.saved.apply()   // light, dark or follow macOS, before any window opens
        let meetings = MeetingStore()
        let calls = CallWatcher(meetings: meetings)
        calls.start()
        WhisperServer.appDidLaunch()
        Updater.shared.reasonToWait = { meetings.activeID != nil ? "Finish the meeting first, then update." : nil }
        Updater.shared.startDailyChecks()
        _appState = State(initialValue: AppState())
        _meetings = State(initialValue: meetings)
        _calls = State(initialValue: calls)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(appState: appState)
                .environment(meetings)
        } label: {
            MenuBarLabel(icon: menuBarIcon, calls: calls)
        }

        Window("Ellie", id: "main") {
            MainWindow()
                .environment(meetings)
        }
        .defaultSize(width: 900, height: 680)
        .windowStyle(.hiddenTitleBar)          // no grey title bar: the page runs to the top, like Granola
        .defaultLaunchBehavior(.suppressed)   // don't pop open at launch

        // First-run setup. Opens by itself until it's been finished once.
        Window("Welcome to Ellie", id: "onboarding") {
            OnboardingView(appState: appState)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .defaultLaunchBehavior(Onboarding.isDone ? .suppressed : .presented)

        // The standard macOS Settings window (Cmd+,).
        Settings {
            SettingsView(appState: appState)
                .environment(meetings)
        }
        .windowResizability(.contentSize)
    }

    private var menuBarIcon: NSImage {
        switch appState.dictation {
        case .listening: MenuBarIcon.listening
        case .transcribing: MenuBarIcon.thinking
        default:
            if meetings.activeID != nil { MenuBarIcon.recording }
            // Still finishing a dictation, or one is waiting for the internet.
            else if appState.isWorkingInBackground { MenuBarIcon.thinking }
            else { MenuBarIcon.idle }
        }
    }
}

/// The menu bar icon. It's on screen the whole time Ellie runs, so it's also
/// where the call prompt borrows SwiftUI's ability to open the main window.
private struct MenuBarLabel: View {
    let icon: NSImage
    let calls: CallWatcher
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(nsImage: icon)
            .onAppear {
                calls.openMainWindow = {
                    openWindow(id: "main")
                    NSApp.activate()
                }
            }
    }
}

/// What's inside Ellie's menu bar menu.
private struct MenuContent: View {
    @Bindable var appState: AppState
    @Environment(MeetingStore.self) private var meetings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        if !appState.hotkeyReady {
            Text("Ellie needs Accessibility permission")
            Button("Open Accessibility Settings") {
                Accessibility.openSettings()
            }
        } else {
            switch appState.dictation {
            case .preparing: Text("Getting the speech model ready")
            case .idle: Text("Hold \(DictationKeyMonitor.shared.key.shortName) to dictate")
            case .listening:
                Text(DictationKeyMonitor.shared.isLocked
                     ? "Listening. Tap \(DictationKeyMonitor.shared.key.shortName) to stop"
                     : "Listening")
            case .transcribing: Text("Transcribing")
            case .problem(let message): Text(message)
            }
            if appState.finishingInBackground > 0 {
                Text(appState.finishingInBackground == 1
                     ? "Finishing 1 dictation in the background"
                     : "Finishing \(appState.finishingInBackground) dictations in the background")
            }
            if appState.waitingForInternet > 0 {
                Text(appState.waitingForInternet == 1
                     ? "1 dictation waiting for the internet"
                     : "\(appState.waitingForInternet) dictations waiting for the internet")
            }
        }

        if !appState.lastTranscript.isEmpty {
            Divider()
            Text("Last: \(appState.lastTranscript)")
            // If there was no text field to paste into, you can still grab it here.
            Button("Copy Last Dictation") {
                TextInserter.copy(appState.lastTranscript)
            }
        }

        Divider()

        if meetings.activeID != nil {
            Button("End Meeting") { meetings.endMeeting() }
        } else {
            Button("Start Meeting") {
                meetings.startMeeting()
                showMainWindow()
            }
        }
        Button("Open Ellie") { showMainWindow() }
            .keyboardShortcut("o")
        Button("Settings…") {
            openSettings()
            NSApp.activate()
        }
        .keyboardShortcut(",")

        Divider()

        Toggle("AI Cleanup (\(appState.aiProvider.name))", isOn: $appState.aiCleanupEnabled)
        if appState.aiCleanupEnabled {
            if let problem = appState.aiProblem {
                Text(problem)
            } else if let delay = appState.lastAIDelay {
                Text("Last cleanup took \(delay.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))")
            }
        }

        Divider()

        UpdateMenuItems()
        Button("Quit Ellie") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private func showMainWindow() {
        openWindow(id: "main")
        NSApp.activate()
    }
}
