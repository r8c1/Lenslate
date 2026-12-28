import AppKit

@MainActor
enum Brand {
    static let menuIcon: NSImage = {
        // The SVG shares the app icon's coordinates. Display the cropped
        // mark at 18 points and let the menu bar show through the A.
        let icon = Bundle.main.url(forResource:"MenuBarIcon",withExtension:"svg")
            .flatMap { NSImage(contentsOf:$0) }
            ?? NSImage(systemSymbolName:"square.on.square",accessibilityDescription:"译镜")!
        icon.size = NSSize(width:18,height:18)
        icon.isTemplate = true
        icon.accessibilityDescription = "译镜"
        return icon
    }()
}
