import SwiftUI

/// Every piece of Ellie's style on one page, for tuning the look.
///
/// To use it: open this file in Xcode and show the canvas (Editor > Canvas,
/// or Option+Cmd+Return). There's a light and a dark preview. Change a
/// color in Assets.xcassets or a size in Theme.swift and the canvas updates.
struct StyleGuideView: View {
    var body: some View {
        ScrollView {
            StyleGuideContent()
        }
        .background(Color.canvas)
    }
}

/// The style guide itself, without scrolling (so it can also be saved as an image).
struct StyleGuideContent: View {
    var body: some View {
            VStack(alignment: .leading, spacing: 28) {
                // Headline
                VStack(alignment: .leading, spacing: 10) {
                    Chip("Style guide")
                    Text.marker("An elephant ", "never", " forgets.", size: 46)
                        .markerHighlight()
                    Text("Dictation and meeting notes that stay on your Mac.")
                        .textStyle(.body)
                        .foregroundStyle(Color.muted)
                }

                // Colors
                section("Colors") {
                    HStack(spacing: 10) {
                        swatch("Canvas", .canvas)
                        swatch("Surface", .surface)
                        swatch("Ink", .ink)
                        swatch("Muted", .muted)
                        swatch("Hairline", .hairline)
                        swatch("Live", .live)
                        swatch("Elephant", .elephantBlue)
                    }
                }

                // Type
                section("Type") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Greeting, Halant 46").textStyle(.greeting).foregroundStyle(Color.ink)
                        Text("Title, Halant 38").textStyle(.title).foregroundStyle(Color.ink)
                        Text.accent("Nothing to remember ", "yet", ".", size: 30)
                        Text("Heading, Halant 21 medium").textStyle(.heading).foregroundStyle(Color.ink)
                        Text("Row title, Geist 15 medium").textStyle(.rowTitle).foregroundStyle(Color.ink)
                        Text("Body, Geist 15. The quick brown fox jumps over the lazy dog, then it keeps going so you can see how two lines sit together.")
                            .textStyle(.body).foregroundStyle(Color.ink)
                            .frame(maxWidth: 460, alignment: .leading)
                        Text("Ellie's additions in the Summary use a softer ink.")
                            .textStyle(.body).foregroundStyle(Color.softInk)
                        Text("Snippet, Geist 13").textStyle(.snippet).foregroundStyle(Color.muted)
                        Text("Caption, Geist 12.5 medium · 12:04").textStyle(.caption).foregroundStyle(Color.muted)
                        Text("Today").textStyle(.label).foregroundStyle(Color.muted)
                    }
                }

                // Buttons and chips
                section("Buttons and chips") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            Button("Start meeting") {}.buttonStyle(.ellie)
                            Button("Not now") {}.buttonStyle(.ellieSecondary)
                            Button("End") {}.buttonStyle(.ellieOutline)
                        }
                        HStack(spacing: 8) {
                            Chip("Today, 4:00 PM")
                            HStack(spacing: 7) {
                                Circle().fill(Color.liveInk).frame(width: 7, height: 7)
                                Text("Recording 12:04")
                            }
                            .textStyle(.caption)
                            .foregroundStyle(Color.liveInk)
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .background(Color.live, in: Capsule())
                        }
                    }
                }

                // A meeting row and a card
                section("Row and card") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 16) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Onboarding copy jam").textStyle(.rowTitle).foregroundStyle(Color.ink)
                                Text("\u{201C}…keep the welcome to one line\u{201D}").textStyle(.snippet).foregroundStyle(Color.muted)
                            }
                            Spacer()
                            Text("2:30 PM").textStyle(.snippet).foregroundStyle(Color.muted)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(Color.surface, in: RoundedRectangle(cornerRadius: EllieRadius.row, style: .continuous))

                        Text("A Surface card, 20pt corners.")
                            .textStyle(.body).foregroundStyle(Color.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .ellieCard()
                    }
                    .frame(maxWidth: 520)
                }
            }
            .padding(32)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.canvas)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased())
                .font(EllieFonts.geist(11, weight: 600))
                .tracking(0.8)
                .foregroundStyle(Color.muted)
            content()
        }
    }

    private func swatch(_ name: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color)
                .frame(width: 64, height: 48)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.hairline))
            Text(name).textStyle(.caption).foregroundStyle(Color.muted)
        }
    }
}

#Preview("Light") {
    StyleGuideView()
        .frame(width: 680, height: 1000)
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    StyleGuideView()
        .frame(width: 680, height: 1000)
        .preferredColorScheme(.dark)
}
