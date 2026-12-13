import AppKit
import SwiftUI

/// The Message Preview card: your dictation split into bubbles, one per
/// message, before anything is sent. Edit or remove a bubble, then
/// "Send in WhatsApp" (Cmd+Return) or Cancel (Esc).
///
/// It floats over the chat app without switching away from it, so after
/// sending you're right back in your conversation.
final class MessagePreview {
    private var panel: NSPanel?

    func show(messages: [String], appName: String, target: NSRunningApplication, onCancel: @escaping () -> Void = {}) {
        close()
        let view = MessagePreviewView(
            initial: messages,
            appName: appName,
            onSend: { [weak self] edited in
                self?.close()
                Task {
                    // Put the chat app back in charge of the keyboard, then send.
                    target.activate()
                    try? await Task.sleep(for: .milliseconds(250))
                    await TextInserter.sendMessages(edited)
                }
            },
            onCancel: { [weak self] in
                self?.close()
                target.activate()
                onCancel()
            }
        )
        let hosting = NSHostingView(rootView: view)
        let size = CGSize(width: 480, height: min(max(hosting.fittingSize.height, 200), 560))
        let panel = PreviewPanel(contentRect: CGRect(origin: .zero, size: size),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.contentView = hosting
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(CGPoint(x: screen.midX - size.width / 2, y: screen.minY + screen.height * 0.22))
        }
        panel.makeKeyAndOrderFront(nil)   // takes typing, without switching apps
        self.panel = panel
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }
}

/// A panel that can take keyboard input (to edit bubbles) while the chat app
/// stays the active app.
private final class PreviewPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

struct MessagePreviewView: View {
    let appName: String
    let onSend: ([String]) -> Void
    let onCancel: () -> Void
    @State private var messages: [String]

    init(initial: [String], appName: String, onSend: @escaping ([String]) -> Void, onCancel: @escaping () -> Void) {
        _messages = State(initialValue: initial)
        self.appName = appName
        self.onSend = onSend
        self.onCancel = onCancel
    }

    private var toSend: [String] {
        messages.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Message preview")
                    .font(EllieFonts.halant(22))
                    .tracking(-0.6)
                    .foregroundStyle(Color.ink)
                Spacer()
                Text("\(toSend.count) \(toSend.count == 1 ? "message" : "messages") to \(appName)")
                    .textStyle(.caption)
                    .foregroundStyle(Color.muted)
            }

            ScrollView {
                VStack(alignment: .trailing, spacing: 8) {
                    ForEach(messages.indices, id: \.self) { index in
                        Bubble(text: $messages[index]) {
                            messages.remove(at: index)
                            if toSend.isEmpty { onCancel() }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .scrollIndicators(.never)
            .frame(maxHeight: 380)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Text("Esc to cancel")
                    .textStyle(.caption)
                    .foregroundStyle(Color.muted)
                Spacer()
                Button("Cancel", action: onCancel)
                    .buttonStyle(.ellieSecondary)
                    .keyboardShortcut(.cancelAction)
                Button("Send in \(appName)  ⌘↩") { onSend(toSend) }
                    .buttonStyle(.ellie)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(toSend.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 464)
        // The shadow goes on the card's shape only, so text and buttons inside stay crisp.
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.canvas)
                .shadow(color: .black.opacity(0.16), radius: 20, y: 8)
        )
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.hairline))
        .padding(8)
    }
}

/// One message, editable in place, with a small remove button on hover.
private struct Bubble: View {
    @Binding var text: String
    let onRemove: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            if hovering {
                Button(action: onRemove) {
                    DoodleIcon(.close, size: 12)
                        .foregroundStyle(Color.muted)
                        .frame(width: 20, height: 20)
                        .background(Color.chip, in: Circle())
                }
                .buttonStyle(.plain)
                .help("Remove this message")
                .padding(.top, 8)
            }
            TextField("", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(EllieFonts.geist(14))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .frame(maxWidth: 380, alignment: .trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .onHover { hovering = $0 }
    }
}
