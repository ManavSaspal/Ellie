import SwiftUI

/// Shows the AI's Markdown notes nicely: headings, bullet points, checkboxes,
/// and **bold** / *italic* text. Simple on purpose: it covers what meeting
/// notes use, not every Markdown feature.
///
/// Pass `authorship` to show your own words in Ink, medium weight, and
/// Ellie's additions in a softer ink.
struct MarkdownView: View {
    let markdown: String
    var authorship: NoteAuthorship? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                view(for: block, isFirst: index == 0)
            }
        }
        .textSelection(.enabled)
    }

    private enum Block {
        case heading(level: Int, text: String)
        case bullet(text: String, indent: Int)
        case checkbox(text: String, done: Bool, indent: Int)
        case paragraph(String)
        case spacer
    }

    private var blocks: [Block] {
        markdown.components(separatedBy: "\n").map { raw in
            let indent = raw.prefix(while: { $0 == " " }).count / 2
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { return .spacer }
            if line.hasPrefix("#") {
                let level = line.prefix(while: { $0 == "#" }).count
                return .heading(level: level, text: line.dropFirst(level).trimmingCharacters(in: .whitespaces))
            }
            for (marker, done) in [("- [ ] ", false), ("- [x] ", true), ("- [X] ", true)] where line.hasPrefix(marker) {
                return .checkbox(text: String(line.dropFirst(marker.count)), done: done, indent: indent)
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                return .bullet(text: String(line.dropFirst(2)), indent: indent)
            }
            return .paragraph(line)
        }
    }

    @ViewBuilder
    private func view(for block: Block, isFirst: Bool) -> some View {
        switch block {
        case .heading(let level, let text):
            inline(text)
                .font(level <= 2 ? EllieFonts.halant(21, weight: .medium) : EllieFonts.geist(15, weight: 600))
                .tracking(level <= 2 ? -0.4 : -0.2)
                .foregroundStyle(Color.ink)
                .padding(.top, isFirst ? 0 : 14)   // no gap above the very first heading
                .padding(.bottom, 2)
        case .bullet(let text, let indent):
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\u{2022}")
                    .font(EllieFonts.geist(15))
                    .foregroundStyle(isMine(text) ? Color.ink : Color.softInk)
                body(text)
            }
            .padding(.leading, 6 + CGFloat(indent) * 18)
        case .checkbox(let text, let done, let indent):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // A hand-drawn box, ticked when done.
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Color.muted, lineWidth: 1.5)
                    .frame(width: 14, height: 14)
                    .overlay { if done { DoodleIcon(.tick, size: 12).foregroundStyle(Color.ink) } }
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                body(text)
            }
            .padding(.leading, CGFloat(indent) * 18)
        case .paragraph(let text):
            body(text)
        case .spacer:
            Color.clear.frame(height: 2)
        }
    }

    /// A line of body text. With authorship: your words in Ink, medium
    /// weight, and Ellie's additions in a softer ink. Without: plain Ink.
    private func body(_ text: String) -> some View {
        let mine = isMine(text)
        return inline(text)
            .font(EllieFonts.geist(15, weight: authorship != nil && mine ? 500 : 400))
            .lineSpacing(6)
            .foregroundStyle(mine ? Color.ink : Color.softInk)
    }

    private func isMine(_ text: String) -> Bool {
        authorship?.isMine(text) ?? true
    }

    /// Bold, italic, code and links inside a line.
    private func inline(_ text: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let attributed = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        return Text(attributed)
    }
}

#Preview("Yours dark, AI grey") {
    MarkdownView(markdown: """
    ## Summary
    We reviewed the **new pill** design and agreed on next steps.

    ## Key points
    - pill color??
      - The dark version reads better on light wallpapers, with a subtle border.
    - onboarding too long
      - Merge the mic and audio permission screens.

    ## Action items
    - [ ] Mock up a three-screen onboarding by Wednesday (You)
    """, authorship: NoteAuthorship(myNotes: "- pill color??\n- onboarding too long"))
    .padding(24)
    .frame(width: 520)
    .background(Color.canvas)
}
