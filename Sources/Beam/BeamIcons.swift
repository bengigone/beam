import AppKit
import SwiftUI

enum BeamIcons {
    /// Crisp template UFO tractor-beam icon for the macOS menu bar, with an optional update indicator dot.
    static func menuBarImage(hasUpdate: Bool = false) -> NSImage {
        let size = NSSize(width: hasUpdate ? 20 : 18, height: 18)
        let image = NSImage(size: size, flipped: true) { _ in
            NSColor.labelColor.setStroke()
            NSColor.labelColor.setFill()

            // Top glass dome
            let dome = NSBezierPath()
            dome.move(to: NSPoint(x: 6.2, y: 6.3))
            dome.curve(
                to: NSPoint(x: 11.8, y: 6.3),
                controlPoint1: NSPoint(x: 6.5, y: 2.3),
                controlPoint2: NSPoint(x: 11.5, y: 2.3)
            )
            dome.lineWidth = 1.4
            dome.lineCapStyle = .round
            dome.stroke()

            // Saucer disc body
            let disc = NSBezierPath(ovalIn: NSRect(x: 2.0, y: 5.7, width: 14.0, height: 4.3))
            disc.lineWidth = 1.4
            disc.stroke()

            // Three small saucer portholes
            for x in [5.5, 9.0, 12.5] {
                let dot = NSBezierPath(ovalIn: NSRect(x: x - 0.65, y: 7.2, width: 1.3, height: 1.3))
                dot.fill()
            }

            // Widening tractor-beam rays
            let leftRay = NSBezierPath()
            leftRay.move(to: NSPoint(x: 6.6, y: 10.6))
            leftRay.line(to: NSPoint(x: 4.2, y: 16.0))
            leftRay.lineWidth = 1.3
            leftRay.lineCapStyle = .round
            leftRay.stroke()

            let rightRay = NSBezierPath()
            rightRay.move(to: NSPoint(x: 11.4, y: 10.6))
            rightRay.line(to: NSPoint(x: 13.8, y: 16.0))
            rightRay.lineWidth = 1.3
            rightRay.lineCapStyle = .round
            rightRay.stroke()

            // Mini message card being beamed upward inside the cone
            let card = NSBezierPath(roundedRect: NSRect(x: 7.1, y: 12.5, width: 3.8, height: 2.4), xRadius: 0.7, yRadius: 0.7)
            card.fill()

            if hasUpdate {
                let badge = NSBezierPath(ovalIn: NSRect(x: 15.2, y: 1.5, width: 4.0, height: 4.0))
                badge.fill()
            }

            return true
        }
        image.isTemplate = true
        return image
    }
}

struct BeamUFOGlyph: View {
    var size: CGFloat = 14

    var body: some View {
        Canvas { context, canvasSize in
            let s = min(canvasSize.width, canvasSize.height) / 18.0
            context.scaleBy(x: s, y: s)

            let stroke = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)

            var dome = Path()
            dome.move(to: CGPoint(x: 6.2, y: 6.3))
            dome.addCurve(
                to: CGPoint(x: 11.8, y: 6.3),
                control1: CGPoint(x: 6.5, y: 2.3),
                control2: CGPoint(x: 11.5, y: 2.3)
            )
            context.stroke(dome, with: .foreground, style: stroke)

            let disc = Path(ellipseIn: CGRect(x: 2.0, y: 5.7, width: 14.0, height: 4.3))
            context.stroke(disc, with: .foreground, style: stroke)

            var rays = Path()
            rays.move(to: CGPoint(x: 6.6, y: 10.6))
            rays.addLine(to: CGPoint(x: 4.3, y: 16.0))
            rays.move(to: CGPoint(x: 11.4, y: 10.6))
            rays.addLine(to: CGPoint(x: 13.7, y: 16.0))
            context.stroke(rays, with: .foreground, style: StrokeStyle(lineWidth: 1.35, lineCap: .round))

            let card = Path(roundedRect: CGRect(x: 7.2, y: 12.6, width: 3.6, height: 2.2), cornerRadius: 0.7)
            context.fill(card, with: .foreground)
        }
        .frame(width: size, height: size)
    }
}
