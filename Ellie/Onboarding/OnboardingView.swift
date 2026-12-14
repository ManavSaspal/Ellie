import AppKit
import SwiftUI

/// First-run setup: a short walk through what Ellie needs, one step per
/// screen, each explaining why before macOS asks. Friends can skip anything
/// and come back later from Ellie's menu bar menu ("Set Up Ellie").
struct OnboardingView: View {
    let appState: AppState
    @Environment(\.dismissWindow) private var dismissWindow

    enum Step: Int, CaseIterable {
        case welcome, microphone, accessibility, callAudio, claude, languages, style, cleanup, dictionary, tryIt
    }

    @State private var step: Step = .welcome
    @State private var micAllowed = SetupChecks.micAllowed
    @State private var accessibilityAllowed = Accessibility.isGranted
    @State private var callAudioAsked = false
    @State private var claude: SetupChecks.ClaudeStatus = .checking
    @State private var tryText = ""
    @FocusState private var tryFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ProgressDots(current: step.rawValue, total: Step.allCases.count)
                .padding(.bottom, 40)
            page
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            footer
        }
        .padding(.horizontal, 44)
        .padding(.top, 52)
        .padding(.bottom, 32)
        .frame(width: 640, height: 680)
        .background(Color.canvas)
        .animation(.easeOut(duration: 0.2), value: step)
        .onAppear {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
        }
        // Keep checking while a step waits on something outside Ellie
        // (a switch in System Settings, a login in Terminal).
        .task(id: step) {
            while !Task.isCancelled {
                accessibilityAllowed = Accessibility.isGranted
                micAllowed = SetupChecks.micAllowed
                if step == .claude { claude = await SetupChecks.claudeStatus() }
                try? await Task.sleep(for: .seconds(step == .claude ? 3 : 1))
            }
        }
    }

    // MARK: Pages

    @ViewBuilder
    private var page: some View {
        switch step {
        case .welcome:
            StepText(
                title: .marker("An elephant ", "never", " forgets.", size: 38, tracking: -1.8),
                message: "Ellie types what you say, anywhere on your Mac, and remembers your meetings for you. Everything stays on this Mac. Setup takes about two minutes.",
                showsElephant: true
            )

        case .microphone:
            StepText(
                title: .marker("First, your ", "microphone", ".", size: 38, tracking: -1.8),
                message: "Ellie listens only while you hold the dictation key or while a meeting is recording. Audio is turned into text on this Mac and never saved."
            ) {
                if micAllowed {
                    StatusLine(done: true, text: "Microphone allowed")
                } else if SetupChecks.micDenied {
                    StatusLine(done: false, text: "Microphone is turned off for Ellie")
                    Button("Open Microphone settings") {
                        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
                    }
                    .buttonStyle(.ellieSecondary)
                } else {
                    Button("Allow microphone") {
                        Task { micAllowed = await SetupChecks.askForMic() }
                    }
                    .buttonStyle(.ellie)
                }
            }

        case .accessibility:
            StepText(
                title: .marker("Next, ", "Accessibility", ".", size: 38, tracking: -1.8),
                message: "This lets Ellie notice when you hold the \(DictationKey.saved.shortName) key, and type your words where your cursor is. Ellie doesn't read what's on your screen."
            ) {
                if accessibilityAllowed {
                    StatusLine(done: true, text: "Accessibility allowed")
                } else {
                    Button("Open Accessibility settings") {
                        Accessibility.askIfNeeded()
                        Accessibility.openSettings()
                    }
                    .buttonStyle(.ellie)
                    Text("Switch on Ellie in the list. This page updates by itself.")
                        .textStyle(.caption)
                        .foregroundStyle(Color.muted)
                }
            }

        case .callAudio:
            StepText(
                title: .marker("Then, the ", "other side", " of calls.", size: 38, tracking: -1.8),
                message: "For meeting notes, Ellie listens to what your Mac plays, like the people on a Zoom or Meet call. No bot joins. macOS calls this System Audio Recording. It's audio only: Ellie never sees your screen."
            ) {
                if callAudioAsked {
                    StatusLine(done: true, text: "Asked. If macOS showed a prompt, click Allow.")
                } else {
                    Button("Allow call audio") {
                        Task {
                            await SetupChecks.askForCallAudio()
                            callAudioAsked = true
                        }
                    }
                    .buttonStyle(.ellie)
                }
            }

        case .claude:
            StepText(
                title: .marker("Now, connect ", "Claude", ".", size: 38, tracking: -1.8),
                message: "Ellie writes meeting notes, and can tidy dictation, using your own Claude Code login. It runs on the Claude plan you already have. No accounts, no keys."
            ) {
                switch claude {
                case .checking:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Checking for Claude Code").textStyle(.body).foregroundStyle(Color.muted)
                    }
                case .ready:
                    StatusLine(done: true, text: "Claude Code is installed and logged in")
                case .notInstalled:
                    StatusLine(done: false, text: "Claude Code isn't installed yet")
                    Text("Open Terminal, paste this line, and press Return:")
                        .textStyle(.caption).foregroundStyle(Color.muted)
                    CommandBox(command: SetupChecks.claudeInstallCommand)
                    terminalButton
                case .loggedOut:
                    StatusLine(done: false, text: "Claude Code needs you to log in")
                    Text("Open Terminal, type this and press Return, then type /login:")
                        .textStyle(.caption).foregroundStyle(Color.muted)
                    CommandBox(command: "~/.local/bin/claude")
                    terminalButton
                }
            }

        case .languages:
            StepText(
                title: .marker("Which ", "languages", "?", size: 38, tracking: -1.8),
                message: "Ellie always understands English. If you speak Hindi, or mix Hindi and English, add Hinglish. It downloads a speech model once, and you can keep setting up while it does."
            ) {
                LanguagesPicker(showsRemove: false)
            }

        case .style:
            StepText(
                title: .marker("Your ", "style", ".", size: 38, tracking: -1.8),
                message: "Ellie writes the way you'd type it, depending on the app: relaxed in chats, polished in email. You can change this anytime in Settings."
            ) {
                StyleTabs()
            }

        case .cleanup:
            StepText(
                title: .marker("How ", "tidy", "?", size: 38, tracking: -1.8),
                message: "Pick how much Ellie cleans up what you say. Exactly what you said is always kept in your history."
            ) {
                CleanupPicker(appState: appState)
            }

        case .dictionary:
            StepText(
                title: .marker("Words ", "you", " use.", size: 38, tracking: -1.8),
                message: "Add names, project words and jargon so Ellie spells them right, in dictation and meeting notes. Your own name is a good start."
            ) {
                DictionaryEditor(showsList: false)
            }

        case .tryIt:
            StepText(
                title: .marker("Try it. ", "Say hello", ".", size: 38, tracking: -1.8),
                message: "Click in the box, hold the \(DictationKey.saved.shortName) key, say something, and let go."
            ) {
                TextEditor(text: $tryText)
                    .focused($tryFieldFocused)
                    .font(EllieFonts.geist(15))
                    .foregroundStyle(Color.ink)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .frame(height: 110)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: EllieRadius.row, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: EllieRadius.row, style: .continuous).strokeBorder(Color.hairline))
                    .onAppear { tryFieldFocused = true }
                if !tryText.isEmpty {
                    StatusLine(done: true, text: "That's it. Ellie lives in your menu bar, as a little mic.")
                } else if appState.dictation == .preparing {
                    StatusLine(done: false, text: "Getting the speech model ready, one moment…")
                } else if !accessibilityAllowed || !micAllowed {
                    StatusLine(done: false, text: "Dictation needs the microphone and Accessibility steps.")
                }
            }
        }
    }

    private var terminalButton: some View {
        Button("Open Terminal") {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                                               configuration: .init())
        }
        .buttonStyle(.ellieSecondary)
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            if step != .welcome {
                Button("Back") { move(-1) }
                    .buttonStyle(.ellieSecondary)
            }
            Spacer()
            Button(primaryLabel) {
                if step == .tryIt { finish() } else { move(1) }
            }
            .buttonStyle(.ellie)
            .keyboardShortcut(.defaultAction)
        }
    }

    private var primaryLabel: String {
        switch step {
        case .welcome: "Get started"
        case .microphone: micAllowed ? "Continue" : "Skip for now"
        case .accessibility: accessibilityAllowed ? "Continue" : "Skip for now"
        case .callAudio: callAudioAsked ? "Continue" : "Skip for now"
        case .claude: claude == .ready ? "Continue" : "Skip for now"
        case .languages: HinglishSetup.shared.isOn ? "Continue" : "Skip for now"
        case .style, .cleanup, .dictionary: "Continue"
        case .tryIt: "Finish"
        }
    }

    private func move(_ delta: Int) {
        if let next = Step(rawValue: step.rawValue + delta) { step = next }
    }

    private func finish() {
        Onboarding.isDone = true
        dismissWindow(id: "onboarding")
        NSApp.setActivationPolicy(.accessory)
    }

    private func open(_ url: String) {
        if let url = URL(string: url) { NSWorkspace.shared.open(url) }
    }
}

// MARK: - Pieces

/// A step's headline, explanation, and whatever controls it needs.
struct StepText<Content: View>: View {
    let title: Text
    let message: String
    /// Ellie the elephant above the headline. Only on the welcome step.
    var showsElephant = false
    @ViewBuilder var content: Content

    init(title: Text, message: String, showsElephant: Bool = false,
         @ViewBuilder content: () -> Content = { EmptyView() }) {
        self.title = title
        self.message = message
        self.showsElephant = showsElephant
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsElephant {
                ElephantFace(width: 120)
                    .padding(.bottom, 28)
            }
            title   // fonts come from Text.marker
                .markerHighlight()
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 14)
            Text(message)
                .textStyle(.body)
                .lineSpacing(3)
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 28)
            VStack(alignment: .leading, spacing: 12) { content }
        }
    }
}

/// A line with a check mark (done) or an empty circle (still to do).
struct StatusLine: View {
    let done: Bool
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if done {
                    DoodleIcon(.tick, size: 11)
                        .foregroundStyle(Color.canvas)
                        .frame(width: 18, height: 18)
                        .background(Color.ink, in: Circle())
                } else {
                    Circle()
                        .strokeBorder(Color.muted, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                        .frame(width: 18, height: 18)
                }
            }
            Text(text).textStyle(.body).foregroundStyle(Color.ink)
        }
    }
}

/// A command to paste into Terminal, with a Copy button.
struct CommandBox: View {
    let command: String
    @State private var copied = false

    var body: some View {
        HStack(spacing: 10) {
            Text(command)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color.ink)
                .textSelection(.enabled)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button(copied ? "Copied" : "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                copied = true
            }
            .font(EllieFonts.geist(12, weight: 500))
            .buttonStyle(.plain)
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .controlFill(in: Capsule())
        }
        .onCard()
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(height: 38)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: EllieRadius.row, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: EllieRadius.row, style: .continuous).strokeBorder(Color.hairline))
    }
}

/// Small dots at the top showing how far along setup is.
struct ProgressDots: View {
    let current: Int
    let total: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { index in
                Capsule()
                    .fill(index <= current ? Color.ink : Color.chip)
                    .frame(width: index == current ? 18 : 6, height: 6)
            }
        }
    }
}
