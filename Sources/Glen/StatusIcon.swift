import AppKit

extension MenuApp {
    /// A template lets AppKit tint the sunrise for light, dark and selected menu bars.
    static let statusIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 20, height: 16), flipped: false) { _ in
            NSColor.black.set()
            let screen = NSBezierPath(roundedRect: NSRect(x: 0.75, y: 3.75, width: 18.5, height: 11.5),
                                      xRadius: 1.75, yRadius: 1.75)
            screen.lineWidth = 1.5
            screen.lineCapStyle = .round
            screen.move(to: NSPoint(x: 10, y: 3.75))
            screen.line(to: NSPoint(x: 10, y: 0.75))
            screen.move(to: NSPoint(x: 6.5, y: 0.75))
            screen.line(to: NSPoint(x: 13.5, y: 0.75))
            screen.stroke()

            // The sun and hills share a silhouette so the valley stays legible at 1×.
            let horizon = NSBezierPath()
            horizon.move(to: NSPoint(x: 1, y: 7.5))
            horizon.curve(to: NSPoint(x: 6.5, y: 8.25), controlPoint1: NSPoint(x: 3, y: 8.25),
                          controlPoint2: NSPoint(x: 5, y: 8.5))
            horizon.appendArc(withCenter: NSPoint(x: 10, y: 8.25), radius: 3.5,
                              startAngle: 180, endAngle: 0, clockwise: true)
            horizon.curve(to: NSPoint(x: 19, y: 7.5), controlPoint1: NSPoint(x: 15, y: 8.5),
                          controlPoint2: NSPoint(x: 17, y: 8.25))
            horizon.line(to: NSPoint(x: 19, y: 6.25))
            horizon.curve(to: NSPoint(x: 10, y: 5.5), controlPoint1: NSPoint(x: 16, y: 7.5),
                          controlPoint2: NSPoint(x: 12, y: 7.5))
            horizon.curve(to: NSPoint(x: 1, y: 6.25), controlPoint1: NSPoint(x: 8, y: 7.5),
                          controlPoint2: NSPoint(x: 4, y: 7.5))
            horizon.close()
            horizon.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Glen"
        return image
    }()
}
