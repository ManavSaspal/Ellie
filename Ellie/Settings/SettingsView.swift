import AppKit
import SwiftUI

/// Ellie's Settings window (Cmd+, or Settings… in the menu bar menu). One calm page of cards,
/// in the same style as the rest of Ellie.
struct SettingsView: View {
    @Bindable var appState: AppState
    @Environment(MeetingStore.self) private var meetings
    @Environment(\.openWindow) private var openWindow

    @State private var dictationKey = DictationKeyMonitor.shared.key
    @State private var notesModel = NotesModel.saved
    @State private var launchAtLogin = LaunchAtLogin.isOn
    @State private var offerOnCalls = CallWatcher.isEnabled
    @State private var splitMessages = MessageChunking.isEnabled
    @State private var keepHistory = DictationHistory.isEnabled
    @State private var previewMessages = MessageChunking.previewFirst
    @State private var nameFromCalendar = CalendarNamer.isEnabled
    @State private var claude: SetupChecks.ClaudeStatus = .checking
    @State private var editingTemplate = false
    @State private var problem: String?

    /// Set when Settings is a page in Ellie's window: shows a Home button to go back.
    var onHome: (() -> Void)? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if let onHome { HomeButton(action: onHome) }
                Text("Settings")
                    .font(EllieFonts.halant(38))
                    .tracking(-1.4)
                    .foregroundStyle(Color.ink)

                SettingsSection("Dictation") {
                    SettingsRow("Dictation key", detail: "Hold it, speak, let go.") {
                        Picker("", selection: $dictationKey) {
                            ForEach(DictationKey.allCases) { Text($0.name).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    DictationKeyOptions(key: dictationKey)
                    SettingsDivider()
                    SettingsRow("Split into messages", detail: "In WhatsApp, Messages, Slack and other chat apps, send one dictation as several messages. Say \"new message\" to split anywhere.") {
                        Toggle("", isOn: $splitMessages).labelsHidden()
                    }
                    if splitMessages {
                        SettingsDivider()
                        SettingsRow("Preview before sending", detail: "Check and edit the messages first. Turn off to send them right away.") {
                            Toggle("", isOn: $previewMessages).labelsHidden()
                        }
                    }
                    SettingsDivider()
                    SpeechEngineRow()
                    DictationSoundsRow()
                }

                WritingSection(title: "Languages", detail: "The languages you dictate in.") { LanguagesPicker() }

                WritingSection(title: "Cleanup", detail: cleanupDetail) {
                    CleanupPicker(appState: appState)
                }

                WritingSection(title: "Style", detail: "How your words are capitalized and punctuated, depending on the app you're dictating into.") {
                    StyleTabs()
                }

                WritingSection(title: "Dictionary", detail: "Names, jargon and spellings Ellie should always get right, in dictation and meeting notes.") {
                    DictionaryEditor()
                }

                SettingsSection("History") {
                    SettingsRow("Keep dictation history", detail: "Your recent dictations, on this Mac only, shown on Ellie's Home. Each keeps exactly what you said.") {
                        Toggle("", isOn: $keepHistory).labelsHidden()
                    }
                    SettingsDivider()
                    SettingsRow("Clear history", detail: "Deletes all saved dictations.") {
                        Button("Clear") { DictationHistory.shared.clear() }.buttonStyle(.ellieSecondary)
                    }
                }

                SettingsSection("Meetings") {
                    SettingsRow("Notes model", detail: "The Claude model that writes your meeting notes.") {
                        Picker("", selection: $notesModel) {
                            ForEach(NotesModel.allCases) { Text($0.name).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    SettingsDivider()
                    SettingsRow("Offer to take notes on calls", detail: "When Zoom, Meet, Teams or another call app starts using your mic, Ellie asks if you want notes.") {
                        Toggle("", isOn: $offerOnCalls).labelsHidden()
                    }
                    SettingsDivider()
                    SettingsRow("Name meetings from your calendar", detail: "Uses the title of the event happening when a meeting starts. macOS asks for calendar access the first time.") {
                        Toggle("", isOn: $nameFromCalendar).labelsHidden()
                    }
                    SettingsDivider()
                    SettingsRow("Notes template", detail: "The shape every meeting's notes follow.") {
                        Button("Edit") { editingTemplate = true }.buttonStyle(.ellieSecondary)
                    }
                    SettingsDivider()
                    SettingsRow("Meetings folder", detail: meetings.folder.path.replacingOccurrences(
                        of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")) {
                        Button("Show") {
                            NSWorkspace.shared.activateFileViewerSelecting([meetings.folder])
                        }
                        .buttonStyle(.ellieSecondary)
                    }
                }

                SettingsSection("Claude") {
                    SettingsRow("Claude Code", detail: claudeDetail) {
                        if claude == .checking {
                            ProgressView().controlSize(.small)
                        } else {
                            Button("Check again") { Task { await refreshClaude() } }
                                .buttonStyle(.ellieSecondary)
                        }
                    }
                }

                SettingsSection("General") {
                    AppearanceRow()
                    SettingsRow("Open at login", detail: "Start Ellie when you log in, so the dictation key always works.") {
                        Toggle("", isOn: $launchAtLogin).labelsHidden()
                    }
                    SettingsDivider()
                    SettingsRow("Setup", detail: "Walk through permissions and the Claude check again.") {
                        Button("Run setup") {
                            openWindow(id: "onboarding")
                            NSApp.activate()
                        }
                        .buttonStyle(.ellieSecondary)
                    }
                }

                if let problem {
                    Text(problem).textStyle(.caption).foregroundStyle(Color.ink)
                }

                Text("Ellie \(Self.version) · Everything stays on this Mac.")
                    .textStyle(.caption)
                    .foregroundStyle(Color.muted)
            }
            .toggleStyle(.switch)
            .frame(maxWidth: onHome == nil ? nil : 640, alignment: .leading)
            .padding(32)
            .padding(.top, onHome == nil ? 0 : 24)   // clear of the window's traffic-light buttons
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
        .frame(width: onHome == nil ? 640 : nil, height: onHome == nil ? 720 : nil)
        .background(Color.canvas)
        .sheet(isPresented: $editingTemplate) { TemplateEditor() }
        .task { await refreshClaude() }
        .onChange(of: dictationKey) { _, key in DictationKeyMonitor.shared.key = key }
        .onChange(of: notesModel) { _, model in NotesModel.saved = model }
        .onChange(of: offerOnCalls) { _, on in CallWatcher.isEnabled = on }
        .onChange(of: splitMessages) { _, on in MessageChunking.isEnabled = on }
        .onChange(of: keepHistory) { _, on in DictationHistory.isEnabled = on }
        .onChange(of: previewMessages) { _, on in MessageChunking.previewFirst = on }
        .onChange(of: nameFromCalendar) { _, on in
            guard on else { CalendarNamer.isEnabled = false; return }
            Task {
                let allowed = CalendarNamer.hasAccess ? true : await CalendarNamer.requestAccess()
                CalendarNamer.isEnabled = allowed
                if !allowed {
                    nameFromCalendar = false
                    problem = "Calendar access is off. Turn it on in System Settings > Privacy & Security > Calendars."
                }
            }
        }
        .onChange(of: launchAtLogin) { _, on in
            do {
                try LaunchAtLogin.set(on)
                problem = nil
            } catch {
                problem = "Couldn't change Open at login: \(error.localizedDescription)"
                launchAtLogin = LaunchAtLogin.isOn
            }
        }
    }

    private var cleanupDetail: String {
        var text = "How much Ellie tidies what you say. Your original is always kept in the history."
        if appState.cleanupLevel.usesClaude, let delay = appState.lastAIDelay {
            text += " The last Claude edit took \(delay.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))."
        }
        return text
    }

    private var claudeDetail: String {
        switch claude {
        case .checking: "Checking…"
        case .ready: "Installed and logged in."
        case .notInstalled: "Not installed. Run setup for the one-line install."
        case .loggedOut: "Installed, but not logged in. Run claude in Terminal and type /login."
        }
    }

    private func refreshClaude() async {
        claude = .checking
        claude = await SetupChecks.claudeStatus()
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1"
    }
}

// MARK: - Pieces

/// A titled card holding a few setting rows.
struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .textStyle(.label)
                .foregroundStyle(Color.muted)
                .padding(.leading, 4)
            VStack(spacing: 0) { content }
                .onCard()
                .background(Color.surface, in: RoundedRectangle(cornerRadius: EllieRadius.card, style: .continuous))
        }
    }
}

/// One setting: a name and short explanation on the left, its control on the right.
struct SettingsRow<Control: View>: View {
    let title: String
    let detail: String?
    @ViewBuilder var control: Control

    init(_ title: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .textStyle(.rowTitle)
                    .foregroundStyle(Color.ink)
                if let detail {
                    Text(detail)
                        .textStyle(.snippet)
                        .foregroundStyle(Color.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }
}

struct SettingsDivider: View {
    var body: some View {
        Rectangle().fill(Color.hairline).frame(height: 1).padding(.leading, 16)
    }
}

/// A titled Settings section that holds a bigger control (cards, a list).
struct WritingSection<Content: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).textStyle(.label).foregroundStyle(Color.muted).padding(.leading, 4)
            VStack(alignment: .leading, spacing: 12) {
                Text(detail).textStyle(.snippet).foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
                content
            }
            .onCard()
            .padding(16)
            .background(Color.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: EllieRadius.card, style: .continuous))
        }
    }
}
