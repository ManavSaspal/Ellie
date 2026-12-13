import SwiftUI

/// Ellie's window. It shows one page at a time, like Granola: Home (the list
/// of meetings), or a single meeting with a "Home" button to go back.
struct MainWindow: View {
    @Environment(MeetingStore.self) private var store
    @State private var editingTemplate = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let id = store.selectedID, store.meeting(id) != nil {
                MeetingView(meetingID: id)
                    .id(id)   // a fresh view per meeting, so typing state never leaks between them
                    .transition(.opacity)
            } else {
                HomeView(editingTemplate: $editingTemplate)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: store.selectedID)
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
