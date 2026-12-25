import AppKit

@MainActor
enum Brand {
    // Draw at menu-bar scale so the open corners and strokes remain separate
    // even at 1x. The system supplies the ink for each menu-bar appearance.
    static let menuIcon: NSImage = {
        let icon = NSImage(size:NSSize(width:20,height:20),flipped:false) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()

            // Rotate one chamfered bracket around the center of the viewfinder.
            let corner = NSBezierPath()
            corner.move(to:NSPoint(x:1,y:6.5))
            corner.line(to:NSPoint(x:1,y:3))
            corner.line(to:NSPoint(x:3,y:1))
            corner.line(to:NSPoint(x:6.5,y:1))
            corner.line(to:NSPoint(x:6.5,y:2.75))
            corner.line(to:NSPoint(x:3.75,y:2.75))
            corner.line(to:NSPoint(x:2.75,y:3.75))
            corner.line(to:NSPoint(x:2.75,y:6.5))
            corner.close()
            let turn = AffineTransform(m11:0,m12:1,m21:-1,m22:0,tX:20,tY:0)
            for _ in 0..<4 {
                corner.fill()
                corner.transform(using:turn)
            }

            // Optical-size 文. Shorten the legs to clear the lower brackets.
            let glyph = NSBezierPath()
            glyph.lineWidth = 1.65
            glyph.lineCapStyle = .square
            glyph.move(to:NSPoint(x:9.5,y:14.9))
            glyph.line(to:NSPoint(x:10.3,y:13.5))
            glyph.move(to:NSPoint(x:5.5,y:12.5))
            glyph.line(to:NSPoint(x:14.5,y:12.5))
            glyph.move(to:NSPoint(x:6.9,y:12))
            glyph.curve(to:NSPoint(x:14.25,y:5.25),
                        controlPoint1:NSPoint(x:8.15,y:8.5),controlPoint2:NSPoint(x:10.9,y:6.35))
            glyph.move(to:NSPoint(x:13.1,y:12))
            glyph.curve(to:NSPoint(x:5.75,y:5.25),
                        controlPoint1:NSPoint(x:11.85,y:8.5),controlPoint2:NSPoint(x:9.1,y:6.35))
            glyph.stroke()
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = "译镜"
        return icon
    }()
}
