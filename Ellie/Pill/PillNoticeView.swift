import SwiftUI

/// A short message in the pill, shown for a few seconds when Ellie couldn't
/// type your words, or you cancelled. Optionally with a button (like Undo)
/// and a thin bar that runs down until the message goes away.
struct PillNoticeView: View {
    let text: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    /// How long the message stays, for the countdown bar.
    var seconds: Double = 3

    @State private var remaining: CGFloat = 1

    var body: some View {
        HStack(spacing: 12) {
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.paper)
                .lineLimit(1)
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.paper)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Color.paper.opacity(0.16), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, actionTitle == nil ? 18 : 7)
        .frame(height: 40)
        .background(Color.liveInk, in: Capsule())
        .overlay(alignment: .bottomLeading) {
            // With a button, a bar shows how long you have to press it.
            if actionTitle != nil {
                GeometryReader { geo in
                    Capsule()
                        .fill(Color.paper.opacity(0.55))
                        .frame(width: max(0, (geo.size.width - 36) * remaining), height: 2)
                        .offset(x: 18, y: geo.size.height - 5)
                }
            }
        }
        .overlay(Capsule().strokeBorder(Color.paper.opacity(0.12)))   // an edge on dark wallpapers
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            withAnimation(.linear(duration: seconds)) { remaining = 0 }
        }
    }
}

#Preview("Notice") {
    PillNoticeView(text: "No text box. Copied, ⌘V to paste")
        .frame(width: 340, height: 64)
}

#Preview("Undo") {
    PillNoticeView(text: "Transcript cancelled", actionTitle: "Undo", action: {}, seconds: 5)
        .frame(width: 300, height: 64)
}
