import SwiftUI

/// Ellie's window. It shows one page at a time, like Granola: Home (the list
/// of meetings), a single meeting, or Settings, each with a "Home" button to go back.
struct MainWindow: View {
    let appState: AppState
    @Environment(MeetingStore.self) private var store
    @State private var editingTemplate = false
    @State private var showingSettings = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            if showingSettings {
                SettingsView(appState: appState, onHome: { showingSettings = false })
                    .transition(.opacity)
            } else if let id = store.selectedID, store.meeting(id) != nil {
                MeetingView(meetingID: id)
                    .id(id)   // a fresh view per meeting, so typing state never leaks between them
                    .transition(.opacity)
            } else {
                HomeView(editingTemplate: $editingTemplate, showingSettings: $showingSettings)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: store.selectedID)
        .animation(.easeOut(duration: 0.15), value: showingSettings)
        // Opening a meeting (from a call prompt, say) leaves Settings.
        .onChange(of: store.selectedID) { _, id in if id != nil { showingSettings = false } }
        .background(Color.canvas)
        .sheet(isPresented: $editingTemplate) {
            TemplateEditor()
        }
        .onAppear {
            // While the window is open, Ellie shows in the Dock and Cmd+Tab
            // like a normal app. When it closes, Ellie goes back to menu bar only.
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
        }
        .onDisappear {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}

/// The "‹ Home" pill at the top of a meeting or Settings. Cmd+[ works too.
struct HomeButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                DoodleIcon(.back, size: 14)
                Text("Home")
            }
            .font(EllieFonts.geist(12.5, weight: 500))
            .foregroundStyle(Color.ink)
            .padding(.leading, 8)
            .padding(.trailing, 12)
            .frame(height: 30)
            .background(Color.surface, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("[", modifiers: .command)
    }
}

/// Edit the template the AI follows when it writes meeting notes.
struct TemplateEditor: View {
    @Environment(MeetingStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Notes template")
                .font(EllieFonts.halant(26))
                .tracking(-1)
                .foregroundStyle(Color.ink)
            Text("Ellie writes every meeting's notes in this shape. Use Markdown headings and bullets, and describe what each section should hold.")
                .textStyle(.body)
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $text)
                .font(EllieFonts.geist(13))
                .foregroundStyle(Color.ink)
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 280)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: EllieRadius.row, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: EllieRadius.row, style: .continuous).strokeBorder(Color.hairline))
            HStack {
                Button("Reset to default") { text = MeetingNotesWriter.defaultTemplate }
                    .buttonStyle(.ellieSecondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .buttonStyle(.ellieSecondary)
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    store.notesTemplate = text
                    dismiss()
                }
                .buttonStyle(.ellie)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 540)
        .background(Color.canvas)
        .onAppear { text = store.notesTemplate }
    }
}
