import AppKit
import CoreText
import SwiftUI

// Ellie's visual foundation: paper and ink, with one soft lime.
// Halant (serif) for greetings, titles and note headings, Instrument Serif
// Italic for a single highlighted word, Geist for everything else.
//
// Colors live in Assets.xcassets (Canvas, Surface, Chip, Ink, Muted,
// Hairline, Live, ElephantBlue) so they can be changed with Xcode's color
// picker, light and dark separately. Xcode turns each one into a name you
// can use in code, like `Color.ink` or `.foregroundStyle(.muted)`.
//
// Lime (`Color.live`) only ever means "live right now" or "just finished".
//
// Open StyleGuideView.swift and its canvas to see everything at once.

// MARK: - Fonts

enum EllieFonts {
    /// Fonts that ship inside Ellie need registering once before use.
    static func register() { _ = registered }

    private static let registered: Bool = {
        let bundle = Bundle.main
        let urls = (bundle.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [])
            + (bundle.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? [])
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return true
    }()

    /// Halant, the serif. Comes in separate files per weight.
    static func halant(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        register()
        let name = switch weight {
        case .light, .thin, .ultraLight: "Halant-Light"
        case .medium: "Halant-Medium"
        case .semibold, .bold, .heavy, .black: "Halant-SemiBold"
        default: "Halant-Regular"
        }
        return .custom(name, fixedSize: size)
    }

    /// Instrument Serif Italic, used for exactly one highlighted word.
    static func accent(_ size: CGFloat) -> Font {
        register()
        return .custom("InstrumentSerif-Italic", fixedSize: size)
    }

    /// Geist, the sans. One "variable" file holds every weight, from 100
    /// (thin) to 900 (black). 400 is regular, 500 medium, 600 semibold.
    static func geist(_ size: CGFloat, weight: CGFloat = 400) -> Font {
        register()
        let wghtAxis = 0x77676874   // the four letters "wght" packed into a number, as fonts expect
        let descriptor = NSFontDescriptor(fontAttributes: [
            .name: "Geist-Regular",
            NSFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [wghtAxis: weight],
        ])
        guard let font = NSFont(descriptor: descriptor, size: size) else { return .system(size: size) }
        return Font(font)
    }
}

// MARK: - Colors that aren't in the asset catalog

extension Color {
    /// Ink that stays dark in dark mode. Text and shapes on lime always use
    /// this, because lime doesn't change between light and dark.
    static let liveInk = Color(red: 0x1A / 255, green: 0x14 / 255, blue: 0x10 / 255)

    /// Cream that stays cream in dark mode, for text on `liveInk`
    /// (like the "Open" button on the live card).
    static let paper = Color(red: 0xFF / 255, green: 0xFD / 255, blue: 0xF8 / 255)

    /// A softer ink for Ellie's additions in the Summary, next to your own
    /// words in full Ink.
    static let softInk = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(red: 0xD6 / 255, green: 0xCC / 255, blue: 0xC2 / 255, alpha: 1)
            : NSColor(red: 0x4A / 255, green: 0x40 / 255, blue: 0x39 / 255, alpha: 1)
    })
}

// MARK: - Type scale

/// The text styles Ellie uses. Each pairs a font with letter spacing.
enum EllieTextStyle {
    case display    // onboarding headlines, Halant 40
    case greeting   // "Good evening.", Halant 46
    case title      // meeting titles, Halant 38
    case heading    // section headings inside notes, Halant 21 medium
    case rowTitle   // meeting names in lists, Geist 15 medium
    case body       // notes, transcripts and most text, Geist 15
    case snippet    // the muted line under a row, Geist 13
    case caption    // chips, buttons, timestamps, Geist 12.5 medium
    case label      // section labels like "Today", Geist 12 medium

    var font: Font {
        switch self {
        case .display: EllieFonts.halant(40)
        case .greeting: EllieFonts.halant(46)
        case .title: EllieFonts.halant(38)
        case .heading: EllieFonts.halant(21, weight: .medium)
        case .rowTitle: EllieFonts.geist(15, weight: 500)
        case .body: EllieFonts.geist(15)
        case .snippet: EllieFonts.geist(13)
        case .caption: EllieFonts.geist(12.5, weight: 500)
        case .label: EllieFonts.geist(12, weight: 500)
        }
    }

    /// Letter spacing in points (negative pulls letters closer).
    var tracking: CGFloat {
        switch self {
        case .display: -2.4
        case .greeting: -2
        case .title: -1.4
        case .heading: -0.3
        case .rowTitle: -0.2
        default: 0
        }
    }

    /// Extra space between lines. Body text sits at about 1.6x line height.
    var lineSpacing: CGFloat {
        self == .body ? 6 : 0
    }
}

extension View {
    func textStyle(_ style: EllieTextStyle) -> some View {
        font(style.font).tracking(style.tracking).lineSpacing(style.lineSpacing)
    }
}

// MARK: - Marker highlight

/// Tags the part of a `Text` that gets the lime marker behind it.
struct MarkerAttribute: TextAttribute {}

/// Paints a lime "marker" stroke behind any text tagged with
/// `MarkerAttribute`, then draws the text on top. Because it works on
/// ordinary `Text`, the highlight wraps onto a new line like any word.
struct MarkerRenderer: TextRenderer {
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            // One marker per line, covering every marked piece on it (the
            // thin spaces around the word can come from a different font, so
            // SwiftUI splits them into separate runs).
            let marked = line.filter { $0[MarkerAttribute.self] != nil }
            guard let first = marked.first else { continue }
            let rect = marked.dropFirst().reduce(first.typographicBounds.rect) { $0.union($1.typographicBounds.rect) }
            do {
                // Slightly uneven corners so it reads as hand-drawn.
                let shape = UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 10,
                                                   bottomTrailingRadius: 6, topTrailingRadius: 12,
                                                   style: .continuous)
                // The ends fade in and out, like a marker pressed down and lifted.
                let live = Color.live
                let gradient = Gradient(stops: [
                    .init(color: live.opacity(0), location: 0.0),
                    .init(color: live, location: 0.03),
                    .init(color: live, location: 0.97),
                    .init(color: live.opacity(0), location: 1.0),
                ])
                context.fill(shape.path(in: rect),
                             with: .linearGradient(gradient,
                                                   startPoint: CGPoint(x: rect.minX, y: rect.midY),
                                                   endPoint: CGPoint(x: rect.maxX, y: rect.midY)))
            }
        }
        for line in layout { context.draw(line) }
    }
}

extension Text {
    /// A headline with one word highlighted: Halant around it, the word in
    /// Instrument Serif Italic on a lime marker.
    /// `Text.marker("Good ", "evening", ".", size: 46)`
    /// Show it with `.markerHighlight()` so the marker gets painted.
    static func marker(_ start: String, _ highlight: String, _ end: String = "",
                       size: CGFloat, tracking: CGFloat = -2) -> Text {
        let first = Text(start).font(EllieFonts.halant(size)).tracking(tracking)
        // Thin spaces give the marker a little room on each side of the word.
        let middle = Text("\u{2009}\(highlight)\u{2009}")
            .font(EllieFonts.accent(size))
            .tracking(-0.5)
            .foregroundStyle(Color.liveInk)
            .customAttribute(MarkerAttribute())
        let last = Text(end).font(EllieFonts.halant(size)).tracking(tracking)
        return Text("\(first)\(middle)\(last)").foregroundStyle(Color.ink)
    }

    /// A headline with one word in Instrument Serif Italic and no marker,
    /// for quieter moments like "Nothing to remember yet."
    static func accent(_ start: String, _ word: String, _ end: String = "",
                       size: CGFloat, tracking: CGFloat = -1) -> Text {
        let first = Text(start).font(EllieFonts.halant(size)).tracking(tracking)
        let middle = Text(word).font(EllieFonts.accent(size)).tracking(-0.3)
        let last = Text(end).font(EllieFonts.halant(size)).tracking(tracking)
        return Text("\(first)\(middle)\(last)").foregroundStyle(Color.ink)
    }
}

extension View {
    /// Paints the lime marker behind any `Text.marker` inside this view.
    func markerHighlight() -> some View { textRenderer(MarkerRenderer()) }
}

// MARK: - Doodled icons

/// Ellie's hand-drawn icons, which replace SF Symbols everywhere you can see.
/// They live in Assets.xcassets/Doodles as template images, so they take
/// whatever color the view gives them (`.foregroundStyle`).
enum Doodle: String {
    case back, calendar, clock, close, more, search, settings, sparkle, stop, template, tick, transcript
}

/// One doodled icon at a given size. `DoodleIcon(.search, size: 15)`
struct DoodleIcon: View {
    let doodle: Doodle
    var size: CGFloat = 16

    init(_ doodle: Doodle, size: CGFloat = 16) {
        self.doodle = doodle
        self.size = size
    }

    var body: some View {
        Image("doodle-\(doodle.rawValue)")
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - Snapshots

extension EnvironmentValues {
    /// True only when the Debug snapshot tool renders a screen. Editable
    /// text fields can't be captured as images, so screens show plain text.
    @Entry var staticText = false
}

// MARK: - Controls on cards

extension EnvironmentValues {
    /// True inside a Surface card. Buttons and chips there fill with Canvas
    /// instead of Surface, or they'd blend into the card.
    @Entry var onCard = false
}

extension View {
    /// Marks this view as a Surface card, so controls inside it use Canvas.
    func onCard() -> some View { environment(\.onCard, true) }

    /// The fill for secondary buttons, chips and fields: Surface on the page,
    /// Canvas on a Surface card.
    func controlFill(in shape: some Shape) -> some View { modifier(ControlFill(shape: shape)) }
}

private struct ControlFill<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.onCard) private var onCard

    func body(content: Content) -> some View {
        content.background(onCard ? Color.canvas : Color.surface, in: shape)
    }
}

// MARK: - Shapes

enum EllieRadius {
    static let card: CGFloat = 20
    static let row: CGFloat = 14
}

// MARK: - Buttons

/// Ellie's buttons are all capsules, 36pt tall.
/// - primary: Ink capsule, Canvas text ("Start meeting", "Take notes")
/// - secondary: Surface capsule, Ink text ("Not now")
/// - outline: Canvas capsule with an Ink border ("End")
struct EllieButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, outline }
    var kind: Kind = .primary
    /// 32pt tall instead of 36, for small cards like the call prompt.
    var small = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(EllieFonts.geist(small ? 12.5 : 13.5, weight: 500))
            .foregroundStyle(kind == .primary ? Color.canvas : Color.ink)
            .padding(.horizontal, small ? 14 : 16)
            .frame(height: small ? 32 : 36)
            .background(background, in: Capsule())
            .modifier(SecondaryFill(isSecondary: kind == .secondary))
            .overlay {
                if kind == .outline { Capsule().strokeBorder(Color.ink, lineWidth: 1.5) }
            }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }

    private var background: Color {
        switch kind {
        case .primary: .ink
        case .secondary: .clear   // filled by SecondaryFill, which knows if it's on a card
        case .outline: .canvas
        }
    }
}

/// Fills a secondary button with Surface, or Canvas when it sits on a card.
private struct SecondaryFill: ViewModifier {
    let isSecondary: Bool

    func body(content: Content) -> some View {
        if isSecondary { content.controlFill(in: Capsule()) } else { content }
    }
}

extension ButtonStyle where Self == EllieButtonStyle {
    static var ellie: EllieButtonStyle { EllieButtonStyle(kind: .primary) }
    static var ellieSecondary: EllieButtonStyle { EllieButtonStyle(kind: .secondary) }
    static var ellieOutline: EllieButtonStyle { EllieButtonStyle(kind: .outline) }
}

// MARK: - Cards and chips

extension View {
    /// A soft rounded panel on the Surface color.
    func ellieCard(padding: CGFloat = 20) -> some View {
        self
            .onCard()
            .padding(padding)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: EllieRadius.card, style: .continuous))
    }
}

/// A small label on a Surface capsule, like "Today, 4:00 PM".
struct Chip: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .textStyle(.caption)
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .controlFill(in: Capsule())
    }
}
