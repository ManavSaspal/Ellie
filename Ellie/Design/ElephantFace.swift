import SwiftUI

/// Ellie the elephant, front face. Only for places with nothing else to look
/// at: the empty state, the call prompt, onboarding. Never on working screens.
///
/// Drawn as two layers from the asset catalog: the blue fill, and the lines
/// on top in Ink. Ink flips to cream in dark mode, so the outline stays
/// visible on a dark window.
struct ElephantFace: View {
    var width: CGFloat = 150
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Image("ellie-face-fill").renderingMode(.template).resizable().interpolation(.high)
                // In dark mode the outline turns cream, so the fill is a faint
                // see-through white instead of blue, letting the outline stand out.
                .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.12) : Color.elephantBlue)
            Image("ellie-face-lines").renderingMode(.template).resizable().interpolation(.high)
                .foregroundStyle(Color.ink)
        }
        .frame(width: width, height: width * 190 / 260)   // the drawing is 260 x 190
        .accessibilityElement()
        .accessibilityLabel("Ellie the elephant")
    }
}

#Preview {
    ElephantFace().padding(40).background(Color.canvas)
}
