import AppKit
import SwiftUI

// The pieces for Ellie's writing settings: style per kind of app, cleanup
// level, dictionary, and dictation history. Used in Settings and onboarding
// (and the history on Home). Styled with the theme so the redesign can
// polish them in one place.

// MARK: - Style

/// Choose a style for one kind of app. Each card shows Ellie's example
/// message written in that style.
struct StylePicker: View {
    let kind: AppKind
    @State private var selected: DictationStyle

    init(kind: AppKind) {
        self.kind = kind
        _selected = State(initialValue: kind.style)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Used in \(kind.appsDescription).")
                .textStyle(.snippet)
                .foregroundStyle(Color.muted)
            HStack(alignment: .top, spacing: 10) {
                ForEach(kind.styles) { style in
                    OptionCard(selected: selected == style, action: {
                        selected = style
                        kind.style = style
                    }) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(style.name).textStyle(.rowTitle).foregroundStyle(Color.ink)
                            Text(style.summary).textStyle(.snippet).foregroundStyle(Color.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 12)
                        SampleBubble(text: style.apply(to: kind.example, in: kind), isEmail: kind == .email)
                    }
                }
            }
        }
    }
}

/// The four kinds of app as tabs, each with its style picker.
struct StyleTabs: View {
    @State private var kind: AppKind = .personal

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("", selection: $kind) {
                ForEach(AppKind.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            StylePicker(kind: kind).id(kind)
        }
    }
}

// MARK: - Cleanup

struct CleanupPicker: View {
    @Bindable var appState: AppState

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(CleanupLevel.allCases) { level in
                OptionCard(selected: appState.cleanupLevel == level, action: { appState.cleanupLevel = level }) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(level.name)
                            .font(EllieFonts.halant(22))
                            .tracking(-0.5)
                            .foregroundStyle(Color.ink)
                        Text(level.summary).textStyle(.snippet).foregroundStyle(Color.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 12)
                    SampleBubble(text: level.example, isEmail: false)
                }
            }
        }
    }
}

// MARK: - Dictionary

struct DictionaryEditor: View {
    @State private var entries = PersonalDictionary.load()
    @State private var newEntry = ""
    @State private var problem: String?
    var showsList = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TextField("Add a name or word, or a replacement like btw -> by the way", text: $newEntry)
                    .textFieldStyle(.plain)
                    .font(EllieFonts.geist(14))
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .controlFill(in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.hairline))
                    .onSubmit(add)
                Button("Add", action: add)
                    .buttonStyle(.ellie)
                    .disabled(newEntry.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if showsList && !entries.isEmpty {
                VStack(spacing: 0) {
                    ForEach(entries) { entry in
                        HStack {
                            if let replacement = entry.replacement {
                                Text("\(entry.word)  →  \(replacement)")
                            } else {
                                Text(entry.word)
                            }
                            Spacer()
                            Button {
                                entries.removeAll { $0 == entry }
                                save()
                            } label: {
                                DoodleIcon(.close, size: 14)
                                    .foregroundStyle(Color.muted)
                            }
                            .buttonStyle(.plain)
                            .help("Remove")
                        }
                        .textStyle(.body)
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        if entry != entries.last {
                            Rectangle().fill(Color.hairline).frame(height: 1)
                        }
                    }
                }
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.hairline))
            } else if !showsList && !entries.isEmpty {
                // In onboarding: the words so far, as chips.
                FlowChips(words: entries.map { entry in entry.replacement.map { "\(entry.word) → \($0)" } ?? entry.word })
            }

            if let problem {
                Text(problem).textStyle(.caption).foregroundStyle(Color.ink)
            }
        }
    }

    private func add() {
        let line = newEntry.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return }
        // Parse it the same way as a line in the file.
        let parsed: PersonalDictionary.Entry
        if let arrow = ["->", "→"].first(where: { line.contains($0) }) {
            let parts = line.components(separatedBy: arrow).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else {
                problem = "A replacement needs words on both sides, like: btw -> by the way"
                return
            }
            parsed = .init(word: parts[0], replacement: parts[1])
        } else {
            parsed = .init(word: line, replacement: nil)
        }
        if !entries.contains(parsed) { entries.append(parsed) }
        newEntry = ""
        save()
    }

    private func save() {
        do {
            try PersonalDictionary.save(entries)
            problem = nil
        } catch {
            problem = "Couldn't save the dictionary: \(error.localizedDescription)"
        }
    }
}

/// Words laid out as wrapping chips.
private struct FlowChips: View {
    let words: [String]
    var body: some View {
        // A simple wrap: rows of up to four chips.
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(stride(from: 0, to: words.count, by: 4)), id: \.self) { start in
                HStack(spacing: 6) {
                    ForEach(words[start..<min(start + 4, words.count)], id: \.self) { Chip($0) }
                }
            }
        }
    }
}

// MARK: - Dictation history

/// Your recent dictations by day, like Wispr's "Today's dictations". Hover a
/// row to copy what Ellie typed, copy exactly what you said, or delete it.
struct DictationHistorySection: View {
    var history = DictationHistory.shared
    /// How many to show; nil for all.
    var limit: Int? = 30
    @State private var search = ""

    private var shown: [DictationHistory.Entry] {
        let matching = search.isEmpty ? history.entries : history.entries.filter {
            $0.final.localizedCaseInsensitiveContains(search) || $0.original.localizedCaseInsensitiveContains(search)
        }
        return limit.map { Array(matching.prefix($0)) } ?? matching
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Dictations").textStyle(.label).foregroundStyle(Color.muted)
                Spacer()
                HStack(spacing: 6) {
                    DoodleIcon(.search, size: 13).foregroundStyle(Color.muted)
                    TextField("Search dictations", text: $search)
                        .textFieldStyle(.plain)
                        .font(EllieFonts.geist(12.5))
                        .frame(width: 140)
                }
            }
            .padding(.horizontal, 4)

            if history.entries.isEmpty {
                Text(DictationHistory.isEnabled
                     ? "Hold \(DictationKey.saved.shortName) and talk. What you say shows up here."
                     : "Dictation history is off. Turn it on in Settings.")
                    .textStyle(.snippet)
                    .foregroundStyle(Color.muted)
                    .padding(.horizontal, 4)
            } else {
                ForEach(Self.days(shown), id: \.title) { day in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(day.title).textStyle(.label).foregroundStyle(Color.muted).padding(.horizontal, 4)
                        VStack(spacing: 0) {
                            ForEach(day.entries) { entry in
                                HistoryRow(entry: entry, onDelete: { history.delete(entry) })
                                if entry != day.entries.last {
                                    Rectangle().fill(Color.hairline).frame(height: 1)
                                }
                            }
                        }
                        .onCard()
                        .background(Color.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.hairline))
                    }
                }
            }
        }
    }

    private struct Day {
        let title: String
        let entries: [DictationHistory.Entry]
    }

    private static func days(_ entries: [DictationHistory.Entry]) -> [Day] {
        var days: [Day] = []
        for entry in entries {
            let title = HomeContent.dayTitle(entry.date)
            if days.last?.title == title {
                days[days.count - 1] = Day(title: title, entries: days[days.count - 1].entries + [entry])
            } else {
                days.append(Day(title: title, entries: [entry]))
            }
        }
        return days
    }
}

private struct HistoryRow: View {
    let entry: DictationHistory.Entry
    let onDelete: () -> Void
    @State private var hovering = false
    @State private var copied: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(entry.date.formatted(date: .omitted, time: .shortened))
                .textStyle(.caption)
                .foregroundStyle(Color.muted)
                .frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.final)
                    .textStyle(.body)
                    .foregroundStyle(Color.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let app = entry.app {
                    Text(app).textStyle(.caption).foregroundStyle(Color.muted)
                }
            }
            Spacer(minLength: 8)
            if hovering || copied != nil {
                HStack(spacing: 6) {
                    rowButton(copied == "final" ? "Copied" : "Copy") { copy(entry.final, as: "final") }
                    if entry.wasEdited {
                        rowButton(copied == "original" ? "Copied" : "What I said") { copy(entry.original, as: "original") }
                            .help("Copy exactly what you said, before cleanup")
                    }
                    Button(action: onDelete) {
                        DoodleIcon(.close, size: 14).foregroundStyle(Color.muted)
                    }
                    .buttonStyle(.plain)
                    .help("Delete")
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private func rowButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(EllieFonts.geist(12, weight: 500))
            .buttonStyle(.plain)
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .controlFill(in: Capsule())
    }

    private func copy(_ text: String, as which: String) {
        TextInserter.copy(text)
        copied = which
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = nil
        }
    }
}

// MARK: - Shared pieces

/// A selectable card, outlined in ink when chosen.
struct OptionCard<Content: View>: View {
    let selected: Bool
    let action: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 200, alignment: .topLeading)
                .background(Color.surface.opacity(selected ? 1 : 0.5),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? Color.ink : Color.hairline, lineWidth: selected ? 1.5 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// An example message, as a chat bubble (or a little email).
struct SampleBubble: View {
    let text: String
    let isEmail: Bool

    var body: some View {
        Text(text)
            .font(EllieFonts.geist(12.5))
            .foregroundStyle(isEmail ? Color.ink : Color.canvas)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isEmail ? Color.canvas : Color.ink,
                        in: RoundedRectangle(cornerRadius: isEmail ? 8 : 14, style: .continuous))
            .overlay {
                if isEmail {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.hairline)
                }
            }
    }
}
