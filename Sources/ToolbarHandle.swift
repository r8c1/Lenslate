import AppKit

// Use only when no full toolbar can fit outside the selection.
final class ToolbarHandle: NSButton {
    private var origin = CGPoint.zero
    private var start = CGPoint.zero
    private var dragged = false
    var toggle: (() -> Void)?
    var moved: (() -> Void)?
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func mouseDown(with event:NSEvent) {
        start = event.locationInWindow
        origin = frame.origin
        dragged = false
    }
    override func mouseDragged(with event:NSEvent) {
        guard let host = superview else { return }
        let dx = event.locationInWindow.x-start.x, dy = start.y-event.locationInWindow.y
        guard dragged || abs(dx)+abs(dy) > 3 else { return }
        dragged = true
        setFrameOrigin(CGPoint(x:max(4,min(host.bounds.width-frame.width-4,origin.x+dx)),
                               y:max(4,min(host.bounds.height-frame.height-4,origin.y+dy))))
        moved?()
    }
    override func mouseUp(with event:NSEvent) { if !dragged { toggle?() } }
}
