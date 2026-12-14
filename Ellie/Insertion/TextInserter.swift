import AppKit
import CoreGraphics

/// Puts dictated text wherever your cursor is, in any app.
///
/// How it works: typing text letter by letter into another app is slow and
/// breaks on emoji and accents. Instead Ellie does what you'd do by hand:
///   1. Remember what's on your clipboard.
///   2. Put the dictated text on the clipboard.
///   3. Press Cmd+V for you.
///   4. A moment later, put your old clipboard back.
///
/// Pressing keys in another app needs the Accessibility permission (the same
/// one the hotkey uses).
enum TextInserter {
    /// How long to wait after Cmd+V before restoring your clipboard. Apps read
    /// the clipboard a little after the keypress; browsers and Electron apps
    /// can take a few hundred milliseconds.
    private static let restoreDelay: Duration = .milliseconds(600)

    /// Marks our temporary clipboard contents so clipboard history apps
    /// (like Raycast or Paste) skip them. Your dictation doesn't pile up there.
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    static func insert(_ text: String) async {
        guard !text.isEmpty, Accessibility.isGranted else { return }
        let pasteboard = NSPasteboard.general

        let saved = snapshot(of: pasteboard)

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        pasteboard.setData(Data(), forType: transientType)
        let ourChange = pasteboard.changeCount

        // A tiny pause so the clipboard write has landed before the app reads it.
        try? await Task.sleep(for: .milliseconds(50))
        pressCommandV()

        try? await Task.sleep(for: restoreDelay)
        // Only restore if nothing else touched the clipboard in the meantime
        // (for example, you copied something yourself).
        guard pasteboard.changeCount == ourChange else { return }
        restore(saved, to: pasteboard)
    }

    /// Sends each message on its own in a chat app: paste it, press Return,
    /// wait for the app to send it, then the next. Your clipboard comes back
    /// at the end.
    static func sendMessages(_ messages: [String]) async {
        guard !messages.isEmpty, Accessibility.isGranted else { return }
        let pasteboard = NSPasteboard.general
        let saved = snapshot(of: pasteboard)
        var ourChange = pasteboard.changeCount

        for message in messages {
            pasteboard.clearContents()
            pasteboard.setString(message, forType: .string)
            pasteboard.setData(Data(), forType: transientType)
            ourChange = pasteboard.changeCount
            try? await Task.sleep(for: .milliseconds(60))
            pressCommandV()
            // Give the app a moment to put the text in its box before sending.
            try? await Task.sleep(for: .milliseconds(180))
            press(key: 0x24)   // Return
            // And a moment to send it and clear the box for the next one.
            try? await Task.sleep(for: .milliseconds(350))
        }

        try? await Task.sleep(for: restoreDelay)
        guard pasteboard.changeCount == ourChange else { return }
        restore(saved, to: pasteboard)
    }

    // MARK: Clipboard

    /// A copy of everything on the clipboard. One copied thing can be stored
    /// in several formats at once (plain text, rich text, an image), so we keep them all.
    private typealias Snapshot = [[NSPasteboard.PasteboardType: Data]]

    private static func snapshot(of pasteboard: NSPasteboard) -> Snapshot {
        (pasteboard.pasteboardItems ?? []).map { item in
            var formats: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { formats[type] = data }
            }
            return formats
        }
    }

    private static func restore(_ snapshot: Snapshot, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let items = snapshot.map { formats in
            let item = NSPasteboardItem()
            for (type, data) in formats { item.setData(data, forType: type) }
            return item
        }
        if !items.isEmpty { pasteboard.writeObjects(items) }
    }

    // MARK: Keyboard

    private static func pressCommandV() {
        let vKey: CGKeyCode = 0x09
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false) else { return }
        // Set the modifier explicitly to just Command, so an Option key that's
        // still held down can't turn this into Option+Cmd+V.
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    /// Presses one key with no modifiers (Shift+Return would add a line
    /// instead of sending, so modifiers are cleared on purpose).
    private static func press(key: CGKeyCode) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return }
        down.flags = []
        up.flags = []
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    // MARK: Is there somewhere to type?

    /// Roles macOS uses for places you can type.
    private static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]

    /// Whether the thing in focus right now takes text. `false` only when
    /// macOS clearly says it doesn't (a button, a list, a web page with no
    /// field selected). `nil` when the app doesn't say, and then Ellie pastes
    /// as usual, so apps with patchy accessibility keep working.
    static func focusAcceptsText() -> Bool? {
        let system = AXUIElementCreateSystemWide()
        // Each question goes to the app you're in. If it's busy, give up quickly
        // (and paste as usual) instead of waiting the default 6 seconds per question.
        AXUIElementSetMessagingTimeout(system, 0.25)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &value)
        guard result == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            dictationLog.info("text box check: no focused element (AX error \(result.rawValue)), pasting as usual")
            return nil
        }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.25)
        let role = attribute(kAXRoleAttribute, of: element) as? String ?? "?"
        let subrole = attribute(kAXSubroleAttribute, of: element) as? String ?? "-"
        dictationLog.info("text box check: focused \(role, privacy: .public) / \(subrole, privacy: .public)")

        if let role = attribute(kAXRoleAttribute, of: element) as? String, textRoles.contains(role) { return true }
        // Text boxes on web pages and in Electron apps say they're editable instead.
        if attribute("AXEditable", of: element) as? Bool == true { return true }
        var settable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success, settable.boolValue {
            return true
        }
        if attribute(kAXSelectedTextRangeAttribute, of: element) != nil { return true }
        return false
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    /// Copies text to the clipboard normally, for the "Copy last dictation" menu
    /// item and when Ellie couldn't type it. A normal copy (not marked
    /// temporary), so it also lands in clipboard history.
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
