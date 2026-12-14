import SwiftUI

/// Languages you dictate in: English always, plus Hinglish (Hindi and English
/// mixed) if you want it. Used in setup and Settings.
struct LanguagesPicker: View {
    /// Settings offers Remove for a downloaded model; setup doesn't need to.
    var showsRemove = true
    @State private var setup = HinglishSetup.shared
    @State private var showsOtherModels = false
    private let whisperIncluded = WhisperCLI.findExecutable() != nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                OptionCard(selected: true, action: {}) {
                    card(name: "English", summary: "Always on. Apple's speech engine, on this Mac.",
                         sample: "Can we move the call to Monday?")
                }
                OptionCard(selected: setup.isOn, action: { setup.isOn ? setup.turnOff() : setup.turnOn() }) {
                    card(name: "Hinglish", summary: "Hindi + English, even in one sentence. Adds a one-time \(setup.model.downloadSize) download; runs on this Mac.",
                         sample: "Kal ki meeting Monday ko shift kar dete hain.")
                }
            }
            if setup.isOn { modelChoice }
            status
            if setup.isOn {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Output style").textStyle(.label).foregroundStyle(Color.muted)
                    HinglishOutputStylePicker()
                }
            }
        }
        .onAppear { setup.refreshMac() }
    }

    /// Which model Hinglish uses, the one that suits this Mac, and the others.
    private var modelChoice: some View {
        VStack(alignment: .leading, spacing: 6) {
            let model = setup.model, recommended = setup.recommended
            Text("\(model == recommended ? "Recommended for your Mac" : "Model"): \(describe(model))")
                .textStyle(.snippet).foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            if model != recommended {
                Text("Recommended for your Mac: \(recommended.name).")
                    .textStyle(.snippet).foregroundStyle(Color.muted)
            }
            Button(showsOtherModels ? "Hide other models" : "Choose another") { showsOtherModels.toggle() }
                .buttonStyle(.plain).textStyle(.caption).underline().foregroundStyle(Color.muted)
            if showsOtherModels {
                ForEach(WhisperModelTier.all.filter { $0 != model }) { tier in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(describe(tier)).textStyle(.snippet).foregroundStyle(Color.ink)
                            Text(tier.summary).textStyle(.snippet).foregroundStyle(Color.muted)
                            if let warning = WhisperDeviceCheck.warning(tier, on: setup.mac) {
                                Text(warning).textStyle(.snippet).foregroundStyle(Color.muted)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(setup.downloading == tier ? "Downloading" : "Use") { setup.choose(tier) }
                            .buttonStyle(.ellieSecondary)
                            .disabled(setup.downloading == tier || WhisperDeviceCheck.diskProblem(tier, on: setup.mac) != nil)
                    }
                }
            }
        }
    }

    /// "Best · 1.1 GB download · uses about 1.5 GB while you dictate".
    private func describe(_ tier: WhisperModelTier) -> String {
        "\(tier.name) · \(tier.downloadSize) download · uses about \(tier.memorySize) while you dictate"
    }

    private func card(name: String, summary: String, sample: String) -> some View {
        Group {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(EllieFonts.halant(22)).tracking(-0.5).foregroundStyle(Color.ink)
                Text(summary).textStyle(.snippet).foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            SampleBubble(text: sample, isEmail: false)
        }
    }

    @ViewBuilder
    private var status: some View {
        switch setup.download {
        case .downloading(let fraction):
            let tier = setup.downloading ?? setup.model
            // Switching: the current model keeps working until the new one is here.
            let switching = WhisperModel.isDownloaded(setup.model) && tier != setup.model
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: fraction).tint(Color.ink)
                HStack {
                    Text(switching
                         ? "Downloading \(tier.name), \(Int(fraction * 100))% of \(tier.downloadSize). Hinglish keeps using \(setup.model.name) until it's done."
                         : "Downloading the Hinglish model, \(Int(fraction * 100))% of \(tier.downloadSize). You can carry on meanwhile.")
                        .textStyle(.snippet).foregroundStyle(Color.muted)
                    Spacer()
                    Button("Cancel") { switching ? setup.cancelDownload() : setup.turnOff() }.buttonStyle(.ellieSecondary)
                }
            }
        case .failed(let problem):
            HStack {
                StatusLine(done: false, text: problem)
                Spacer()
                Button("Try again") { setup.retry() }.buttonStyle(.ellieSecondary)
            }
        case .ready:
            HStack {
                if !whisperIncluded {
                    StatusLine(done: false, text: "Whisper isn't included in this copy of Ellie, so dictation stays in English.")
                } else if setup.isOn {
                    StatusLine(done: true, text: "Hinglish is ready. Dictation uses Whisper.")
                } else {
                    StatusLine(done: true, text: "The Hinglish model is downloaded (\(setup.model.downloadSize)).")
                }
                Spacer()
                if showsRemove {
                    Button("Remove") { setup.remove() }.buttonStyle(.ellieSecondary)
                        .help("Deletes the Hinglish model to free up \(setup.model.downloadSize), and goes back to English only.")
                }
            }
        case .notDownloaded:
            EmptyView()
        }
    }
}

/// WhatsApp Roman, Devanagari or As spoken.
struct HinglishOutputStylePicker: View {
    @State private var style = HinglishOutputStyle.saved

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("", selection: $style) {
                ForEach(HinglishOutputStyle.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(style.summary).textStyle(.snippet).foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: style) { _, style in HinglishOutputStyle.saved = style }
    }
}

/// The Speech engine line in Settings: which engine hears your dictation.
struct SpeechEngineRow: View {
    @State private var setup = HinglishSetup.shared

    var body: some View {
        SettingsRow("Speech engine", detail: usesWhisper
                    ? "Whisper for dictation (Hindi and English), Apple's engine for meetings. Both run on this Mac. Audio never leaves it."
                    : "Apple's on-device speech recognition. Audio never leaves this Mac.") {
            Text(usesWhisper ? "Whisper" : "Apple").textStyle(.body).foregroundStyle(Color.muted)
        }
    }

    private var usesWhisper: Bool { setup.isOn && setup.download == .ready && WhisperCLI.findExecutable() != nil }
}
