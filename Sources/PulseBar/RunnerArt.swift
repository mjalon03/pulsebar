import AppKit

enum RunnerArt {
    static func frame(_ index: Int) -> NSImage {
        let size = NSSize(width: 30, height: 18)
        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }

        NSColor.black.setFill()
        NSColor.black.setStroke()

        let phase = index % 4
        let bounce: CGFloat = (phase == 1 || phase == 2) ? 1 : 0

        let body = NSBezierPath(roundedRect: NSRect(x: 7, y: 6 + bounce, width: 13, height: 6), xRadius: 3, yRadius: 3)
        body.fill()

        let head = NSBezierPath(ovalIn: NSRect(x: 17.5, y: 8 + bounce, width: 8, height: 7))
        head.fill()

        let ear = NSBezierPath()
        ear.move(to: NSPoint(x: 19.5, y: 13.5 + bounce))
        ear.line(to: NSPoint(x: 20.5, y: 17.5 + bounce))
        ear.line(to: NSPoint(x: 22.2, y: 13.8 + bounce))
        ear.close()
        ear.fill()

        let ear2 = NSBezierPath()
        ear2.move(to: NSPoint(x: 22.4, y: 13.6 + bounce))
        ear2.line(to: NSPoint(x: 24.2, y: 17.2 + bounce))
        ear2.line(to: NSPoint(x: 25.2, y: 13.2 + bounce))
        ear2.close()
        ear2.fill()

        let tail = NSBezierPath()
        tail.move(to: NSPoint(x: 8, y: 10 + bounce))
        tail.curve(
            to: NSPoint(x: 2.5, y: 15 + bounce),
            controlPoint1: NSPoint(x: 4, y: 10 + bounce),
            controlPoint2: NSPoint(x: 2, y: 13 + bounce)
        )
        tail.lineWidth = 1.6
        tail.lineCapStyle = .round
        tail.stroke()

        let strides: [(CGFloat, CGFloat)] = [
            (9, 0),
            (12.5, 2.2),
            (16, 0.4),
            (19, 2.0),
        ]
        let shift = CGFloat(phase) * 0.7
        for (baseX, lift) in strides {
            let x = baseX + (phase.isMultiple(of: 2) ? 0 : shift)
            let leg = NSBezierPath()
            leg.move(to: NSPoint(x: x, y: 7 + bounce))
            leg.line(to: NSPoint(x: x + (lift > 1 ? 1.4 : -0.4), y: 1.5 + lift))
            leg.lineWidth = 1.5
            leg.lineCapStyle = .round
            leg.stroke()
        }

        image.isTemplate = true
        return image
    }
}
