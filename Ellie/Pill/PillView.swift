import SwiftUI

/// The dictation pill: a small ink capsule. While you talk, lime bars move
/// with your voice. While Ellie tidies the text, three lime dots pulse.
/// The capsule stays dark in dark mode too, because lime needs ink behind it.
struct PillView: View {
    let state: AppState.Dictation
    /// Standing upright, for the left and right edges of the screen.
    var vertical = false
    /// For previews and snapshots, a fixed loudness instead of the real mic.
    var previewLevel: Float? = nil

    var body: some View {
        capsule
            .rotationEffect(.degrees(vertical ? 90 : 0))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var capsule: some View {
        Group {
            if state == .transcribing {
                ThinkingDots()
                    .padding(.horizontal, 24)
            } else {
                LevelBars(previewLevel: previewLevel)
                    .padding(.horizontal, 20)
            }
        }
        .pillCapsule()
    }
}

extension View {
    /// The pill's look: an ink capsule 40pt tall. Shared by the waveform chip
    /// and the message chip, so they're always exactly the same size.
    func pillCapsule() -> some View {
        frame(height: 40)
            .background(Color.liveInk, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.paper.opacity(0.12)))   // an edge on dark wallpapers
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }
}

/// Seven bars that follow how loud you are, tallest in the middle.
private struct LevelBars: View {
    var previewLevel: Float? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let shape: [CGFloat] = [0.45, 0.7, 0.9, 1, 0.9, 0.7, 0.45]

    var body: some View {
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let level = CGFloat(previewLevel ?? MicLevel.shared.value)
            HStack(spacing: 3) {
                ForEach(shape.indices, id: \.self) { index in
                    // A little wobble per bar so even steady speech looks alive.
                    // With Reduce Motion on, the bars only follow your voice.
                    let wobble = reduceMotion ? 1 : 0.7 + 0.3 * sin(time * (6 + Double(index) * 1.3) + Double(index))
                    Capsule()
                        .fill(Color.live)
                        .frame(width: 3, height: 4 + 16 * level * shape[index] * wobble)
                }
            }
            .frame(height: 20)
            .animation(.easeOut(duration: 0.08), value: level)
        }
    }
}

/// Three dots taking turns: each fades from 30% to full and lifts 3pt on a
/// 1.2 second loop, 0.2 seconds after the one before. Still with Reduce Motion.
struct ThinkingDots: View {
    var color: Color = .live
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 7) {
                ForEach(0..<3, id: \.self) { index in
                    let lift = reduceMotion ? [1, 0.5, 0][index] : lift(index, time)
                    Circle()
                        .fill(color)
                        .frame(width: 6, height: 6)
                        .opacity(0.3 + 0.7 * lift)
                        .offset(y: -3 * lift)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// 0 → 1 → 0, peaking 40% into the loop, eased like the CSS.
    private func lift(_ index: Int, _ time: TimeInterval) -> Double {
        let phase = ((time - Double(index) * 0.2) / 1.2).truncatingRemainder(dividingBy: 1)
        let p = phase < 0 ? phase + 1 : phase
        let t = p < 0.4 ? p / 0.4 : (1 - p) / 0.6
        return (1 - cos(.pi * t)) / 2
    }
}

// Live previews in Xcode's canvas (Editor > Canvas), handy for redesigning.
#Preview("Listening") {
    PillView(state: .listening, previewLevel: 0.7)
        .frame(width: 160, height: 60)
        .background(Color.canvas)
}

#Preview("Thinking") {
    PillView(state: .transcribing)
        .frame(width: 160, height: 60)
        .background(Color.canvas)
}
