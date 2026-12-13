import SwiftUI

// The building blocks of the meeting screen: the floating capsules at the
// bottom, the My notes / Transcript / Summary tabs with their hand-drawn
// squiggle, the transcript list, and the chips under the title.

// MARK: - Floating capsules

/// A 44pt capsule floating at the bottom of the meeting page.
/// - ink: dark, for "Transcribing" and "Enhancing notes"
/// - live: lime, for "Notes written"
/// - outline: paper with an Ink border, for "End"
///
/// The ink and live kinds use colors that don't flip in dark mode, because
/// they hold lime bars or sit on lime, and lime stays the same in both.
struct FloatingCapsule<Content: View>: View {
    enum Kind { case ink, live, outline }
    var kind: Kind = .ink
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: kind == .outline ? 7 : 10) { content }
            .font(EllieFonts.geist(13.5, weight: 500))
            .foregroundStyle(foreground)
            .padding(.horizontal, kind == .outline ? 18 : 20)
            .frame(height: 44)
            .background(background, in: Capsule())
            .overlay {
                switch kind {
                case .outline: Capsule().strokeBorder(Color.ink, lineWidth: 1.5)
                case .ink: Capsule().strokeBorder(Color.hairline)   // invisible in light mode, an edge on a dark window
                case .live: EmptyView()
                }
            }
            .contentShape(Capsule())
    }

    private var foreground: Color {
        switch kind {
        case .ink: .paper
        case .live: .liveInk
        case .outline: .ink
        }
    }

    private var background: Color {
        switch kind {
        case .ink: .liveInk
        case .live: .live
        case .outline: .canvas
        }
    }
}

// MARK: - Tabs

/// The three views of a meeting.
enum MeetingTab: String, CaseIterable {
    case notes = "My notes"
    case transcript = "Transcript"
    case summary = "Summary"
}

/// My notes · Transcript · Summary, with a hairline under the row and the
/// hand-drawn squiggle under the active tab. The squiggle slides between
/// tabs when you switch.
struct MeetingTabBar: View {
    @Binding var selection: MeetingTab
    /// Shows a small dot after "Transcript" while new words are arriving.
    var transcriptIsLive = false

    @Namespace private var squiggle

    var body: some View {
        HStack(spacing: 30) {
            ForEach(MeetingTab.allCases, id: \.self) { tab in
                Button { selection = tab } label: { label(tab) }
                    .buttonStyle(.plain)
            }
            Spacer()
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.hairline).frame(height: 1)
        }
        .animation(.spring(duration: 0.35, bounce: 0.2), value: selection)
    }

    private func label(_ tab: MeetingTab) -> some View {
        let selected = selection == tab
        return HStack(spacing: 6) {
            if tab == .summary { DoodleIcon(.sparkle, size: 15) }
            Text(tab.rawValue)
            if tab == .transcript && transcriptIsLive {
                Circle().fill(Color.ink).frame(width: 7, height: 7)
            }
        }
        .font(EllieFonts.geist(14.5, weight: 500))
        .tracking(-0.2)
        .foregroundStyle(selected ? Color.ink : Color.muted)
        .frame(height: 40)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            if selected {
                Squiggle()
                    .stroke(Color.ink, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    .frame(height: 8)
                    .padding(.horizontal, -4)
                    .offset(y: 3.5)
                    .matchedGeometryEffect(id: "squiggle", in: squiggle)
            }
        }
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// The hand-drawn underline from tab-squiggle.svg, as a SwiftUI shape. Drawn
/// here instead of from the SVG so the line stays 2.4pt thick at any width.
nonisolated struct Squiggle: Shape {
    func path(in rect: CGRect) -> Path {
        // The SVG's path lives in a 100 x 8 box; stretch it to fit.
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x / 100 * rect.width, y: rect.minY + y / 8 * rect.height)
        }
        var path = Path()
        path.move(to: p(2, 5))
        path.addCurve(to: p(50, 4), control1: p(18, 2), control2: p(30, 7))
        path.addCurve(to: p(98, 3), control1: p(68, 1), control2: p(82, 6))
        return path
    }
}

// MARK: - Transcript

/// Everything said so far, plus the words still being heard (faded).
/// Lives in the Transcript tab.
struct TranscriptList: View {
    let lines: [TranscriptLine]
    let partials: [String: String]
    @Environment(\.staticText) private var staticText

    private var livePartials: [(speaker: String, text: String)] {
        partials.filter { !$0.value.isEmpty }.sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
    }

    var body: some View {
        if lines.isEmpty && livePartials.isEmpty {
            Text("Nothing said yet.")
                .textStyle(.body)
                .foregroundStyle(Color.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else if staticText {
            rows.frame(maxHeight: .infinity, alignment: .top)
        } else {
            ScrollView {
                rows.padding(.bottom, 100)   // room above the floating capsules
            }
            .scrollIndicators(.never)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
        }
    }

    private var rows: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                TranscriptRow(speaker: line.speaker, time: Meeting.clock(line.time), text: line.text)
            }
            ForEach(livePartials, id: \.speaker) { partial in
                TranscriptRow(speaker: partial.speaker, time: nil, text: partial.text)
                    .opacity(0.5)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TranscriptRow: View {
    let speaker: String
    let time: String?
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(speaker).foregroundStyle(Color.ink)
                if let time { Text(time).foregroundStyle(Color.muted) }
            }
            .textStyle(.caption)
            Text(text)
                .textStyle(.body)
                .foregroundStyle(Color.ink)
                .textSelection(.enabled)
        }
    }
}

// MARK: - Chips

/// A small capsule under the meeting title, like "Today, 4:00 PM" with a
/// doodled calendar. The live one ("Recording 12:04") is lime with an ink dot.
struct MetaChip: View {
    let icon: Doodle?
    let text: String
    var live = false

    var body: some View {
        HStack(spacing: 6) {
            if live {
                Circle().frame(width: 8, height: 8)
            } else if let icon {
                DoodleIcon(icon, size: 14)
            }
            Text(text).monospacedDigit()
        }
        .textStyle(.caption)
        .foregroundStyle(live ? Color.liveInk : Color.ink)
        .padding(.horizontal, 11)
        .frame(height: 28)
        .background(live ? Color.live : Color.chip, in: Capsule())
    }
}

#Preview("Capsules") {
    VStack(spacing: 16) {
        HStack(spacing: 10) {
            FloatingCapsule {
                VoiceBars(heights: [8, 13, 17, 11, 18, 14, 9])
                Text("Transcribing")
            }
            FloatingCapsule(kind: .outline) {
                DoodleIcon(.stop, size: 14)
                Text("End")
            }
        }
        HStack(spacing: 10) {
            FloatingCapsule {
                DoodleIcon(.sparkle, size: 16).foregroundStyle(Color.live)
                Text("Enhancing notes")
            }
            FloatingCapsule(kind: .live) {
                DoodleIcon(.tick, size: 16)
                Text("Notes written")
            }
        }
    }
    .padding(40)
    .background(Color.canvas)
}

#Preview("Tabs") {
    @Previewable @State var tab = MeetingTab.notes
    MeetingTabBar(selection: $tab, transcriptIsLive: true)
        .padding(40)
        .frame(width: 600)
        .background(Color.canvas)
}
