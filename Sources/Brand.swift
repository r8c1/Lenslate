import AppKit

@MainActor
enum Brand {
    // Read the signed bundle directly. Launch Services may still have an
    // older build with the same bundle identifier registered.
    static func appIcon(in bundle:Bundle = .main) -> NSImage? {
        guard let name = bundle.object(forInfoDictionaryKey:"CFBundleIconFile") as? String,
              let url = bundle.url(forResource:name,withExtension:"icns") else { return nil }
        return NSImage(contentsOf:url)
    }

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
