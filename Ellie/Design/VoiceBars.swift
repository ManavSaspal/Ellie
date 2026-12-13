import SwiftUI

/// Little bars that breathe while Ellie is listening. Each bar grows between
/// 40% and 100% of its height on a 1.1 second loop, and they're staggered so
/// they never move together. With Reduce Motion on, they stay still.
struct VoiceBars: View {
    var color: Color = .live
    /// The tallest height of each bar. The number of entries sets how many bars.
    var heights: [CGFloat] = [8, 13, 17, 11, 18]
    var barWidth: CGFloat = 3
    var spacing: CGFloat = 3

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far into the loop each bar starts, so they're out of step.
    private static let offsets: [Double] = [0, 0.75, 0.3, 0.9, 0.15, 0.6, 0.45]
    private static let period = 1.1

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: spacing) {
                ForEach(heights.indices, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(width: barWidth, height: heights[index])
                        .scaleEffect(y: reduceMotion ? 1 : scale(index, time))
                }
            }
            .frame(height: heights.max() ?? 18)
        }
        .accessibilityHidden(true)
    }

    /// 0.4 → 1 → 0.4 with an ease-in-out curve on each half, like the CSS.
    private func scale(_ index: Int, _ time: TimeInterval) -> CGFloat {
        let offset = Self.offsets[index % Self.offsets.count]
        let phase = (time / Self.period + offset).truncatingRemainder(dividingBy: 1)
        let half = phase < 0.5 ? phase * 2 : (1 - phase) * 2   // 0 → 1 → 0
        let eased = (1 - cos(.pi * half)) / 2
        return 0.4 + 0.6 * eased
    }
}

#Preview {
    HStack(spacing: 20) {
        VoiceBars()
            .frame(width: 44, height: 44)
            .background(Color.liveInk, in: Circle())
        VoiceBars(heights: [8, 12, 18, 10, 20, 8, 8])
    }
    .padding(40)
    .background(Color.live)
}
