import SwiftUI

/// A short message in the pill, shown for a few seconds when Ellie couldn't
/// type your words and copied them instead.
struct PillNoticeView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.paper)
            .lineLimit(1)
            .padding(.horizontal, 18)
            .frame(height: 40)
            .background(Color.liveInk, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.paper.opacity(0.12)))   // an edge on dark wallpapers
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview("Notice") {
    PillNoticeView(text: "Discarded. Copied, ⌘V to paste")
        .frame(width: 340, height: 64)
}
