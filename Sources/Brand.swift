import AppKit

@MainActor
enum Brand {
    // The colored application artwork is intentionally separate from the
    // single-color status item. macOS tints this template to match the menu bar.
    static let menuIcon: NSImage = {
        let icon = NSImage(size:NSSize(width:20,height:20),flipped:false) { _ in
            NSColor.black.setStroke()
            let rim = NSBezierPath(ovalIn:NSRect(x:1.5,y:5.0,width:13.7,height:13.7))
            rim.lineWidth = 1.65
            rim.stroke()
            let handle = NSBezierPath()
            handle.lineCapStyle = .round
            handle.lineWidth = 2.65
            handle.move(to:NSPoint(x:13.5,y:6.6))
            handle.line(to:NSPoint(x:18.0,y:2.1))
            handle.stroke()
            let glyph = NSBezierPath()
            glyph.lineWidth = 1.25
            glyph.lineCapStyle = .round
            glyph.move(to:NSPoint(x:8.05,y:15.9))
            glyph.line(to:NSPoint(x:8.55,y:15.0))
            glyph.move(to:NSPoint(x:4.8,y:13.8))
            glyph.line(to:NSPoint(x:11.9,y:13.8))
            glyph.move(to:NSPoint(x:10.3,y:13.65))
            glyph.curve(to:NSPoint(x:5.1,y:8.3),controlPoint1:NSPoint(x:9.7,y:11.25),controlPoint2:NSPoint(x:7.8,y:9.4))
            glyph.move(to:NSPoint(x:6.35,y:12.7))
            glyph.curve(to:NSPoint(x:11.65,y:8.3),controlPoint1:NSPoint(x:7.3,y:10.5),controlPoint2:NSPoint(x:9.35,y:9.0))
            glyph.stroke()
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = "译镜"
        return icon
    }()
}
