import AppKit
import SwiftUI

/// The small icons Ellie shows in the menu bar, drawn by hand like the rest
/// of the app: Ellie's face when idle, a mic with sound waves while listening or
/// recording a meeting, and a thought cloud while thinking.
///
/// Menu bar icons are "template" images: drawn in black only, which macOS
/// then tints black or white to match the menu bar. The mics live in
/// Assets.xcassets/MenuBar; the cloud is drawn below.
enum MenuBarIcon {
    /// Ellie's face, in outline (a heavier-lined copy of ellie-face-lines).
    static let idle = icon("menubar-ellie", width: 24, label: "Ellie")
    static let listening = icon("menubar-listening", width: 24, label: "Listening")
    static let thinking = thoughtCloud()

    /// A meeting recording uses the listening mic too.
    static var recording: NSImage { listening }

    /// The thought cloud from menubar-thinking.svg, drawn in code. Apple's SVG
    /// renderer draws the cut-out dots blurry (it doesn't handle SVG masks
    /// well), so here the dots are cut out of the cloud directly.
    private static func thoughtCloud() -> NSImage {
        // flipped: true makes y point down, like the SVG, so its numbers work as is.
        let image = NSImage(size: NSSize(width: 21, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: 0.75, y: 0.75)   // the SVG is 28 x 24, drawn at 21 x 18
            context.setFillColor(.black)
            context.setStrokeColor(.black)

            let cloud = CGMutablePath()
            cloud.move(to: CGPoint(x: 9, y: 15.5))
            cloud.addCurve(to: CGPoint(x: 7, y: 9.3), control1: CGPoint(x: 4.5, y: 15.8), control2: CGPoint(x: 3.2, y: 10.5))
            cloud.addCurve(to: CGPoint(x: 13.8, y: 6.8), control1: CGPoint(x: 6.8, y: 5.2), control2: CGPoint(x: 12, y: 4))
            cloud.addCurve(to: CGPoint(x: 21.6, y: 8.8), control1: CGPoint(x: 15.8, y: 3.6), control2: CGPoint(x: 21.6, y: 4.6))
            cloud.addCurve(to: CGPoint(x: 20.8, y: 15.5), control1: CGPoint(x: 25.6, y: 9.4), control2: CGPoint(x: 25.4, y: 15.6))
            cloud.closeSubpath()
            context.addPath(cloud)
            context.setLineWidth(2)
            context.setLineJoin(.round)
            context.drawPath(using: .fillStroke)

            // The three "thinking" dots, cut out of the cloud.
            context.setBlendMode(.clear)
            for x in [11.0, 14.5, 18.0] {
                context.fillEllipse(in: CGRect(x: x - 1.3, y: 11 - 1.3, width: 2.6, height: 2.6))
            }
            context.setBlendMode(.normal)

            // The two little bubbles trailing off.
            context.fillEllipse(in: CGRect(x: 7 - 1.7, y: 19 - 1.7, width: 3.4, height: 3.4))
            context.fillEllipse(in: CGRect(x: 3.8 - 1.1, y: 22 - 1.1, width: 2.2, height: 2.2))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Thinking"
        return image
    }

    private static func icon(_ name: String, width: CGFloat, label: String) -> NSImage {
        guard let image = NSImage(named: name)?.copy() as? NSImage else { return NSImage() }
        image.size = NSSize(width: width, height: 18)   // the SVGs are 24 units tall, drawn at 18pt
        image.isTemplate = true
        image.accessibilityDescription = label
        return image
    }
}
