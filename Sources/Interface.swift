import SwiftUI

// Avoid the macros plugin dependency on Command Line Tools builds.
typealias LocalState<Value> = SwiftUI.State<Value>

extension NSColor {
    convenience init(hex n: Int) {
        self.init(srgbRed: CGFloat((n >> 16) & 255)/255, green: CGFloat((n >> 8) & 255)/255,
                  blue: CGFloat(n & 255)/255, alpha: 1)
    }
}

// Keep window and document colors separate. The OCR sample needs actual RGB
// pixels, while window controls can resolve their colors at display time.
enum Palette {
    private static func adaptive(_ light:Int, _ dark:Int) -> NSColor {
        NSColor(name:nil) { appearance in
            NSColor(hex:appearance.bestMatch(from:[.aqua, .darkAqua]) == .darkAqua ? dark : light)
        }
    }

    static let window = adaptive(0xF5F6F6, 0x191B1D)
    static let background = Color(nsColor:window)
    static let paper = Color(nsColor:adaptive(0xFFFFFF, 0x24272A))
    static let ink = Color(nsColor:adaptive(0x1B2426, 0xF0F3F3))
    static let secondary = Color(nsColor:adaptive(0x465255, 0xC0C8CA))
    static let muted = Color(nsColor:adaptive(0x626C70, 0xA2ADB0))
    static let rule = ink.opacity(0.10)
    static let accent = Color(nsColor:adaptive(0x006D60, 0x7CE6CC))
    static let onAccent = Color(nsColor:adaptive(0xFFFFFF, 0x102621))
    static let warning = Color(nsColor:adaptive(0x985208, 0xFFBD76))
    static let overlay = NSColor(hex:0x20272A)
}

extension View {
    func paperPanel(radius:CGFloat = 12) -> some View {
        let shape = RoundedRectangle(cornerRadius:radius,style:.continuous)
        return background(Palette.paper,in:shape)
            .overlay(shape.strokeBorder(Palette.rule,lineWidth:1).allowsHitTesting(false))
    }
}

// Use a native Button for shortcuts, focus and VoiceOver, with the same
// feedback whether the window is active or a non-activating translation panel.
struct LensButton: ButtonStyle {
    enum Kind { case primary, secondary, quiet }
    let kind: Kind
    let compact: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @LocalState private var hovering = false

    init(_ kind:Kind = .secondary, compact:Bool = false) {
        self.kind = kind
        self.compact = compact
    }

    func makeBody(configuration:Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius:8,style:.continuous)
        let feedback = configuration.isPressed ? 0.12 : hovering ? 0.06 : 0
        let fill = kind == .primary ? Palette.accent : kind == .secondary ? Palette.paper : Color.clear
        return configuration.label
            .font(.system(size:compact ? 12 : 13,weight:.medium))
            .foregroundStyle(kind == .primary ? Palette.onAccent : kind == .secondary ? Palette.ink : Palette.secondary)
            .padding(.horizontal,compact ? 8 : 12)
            .frame(height:compact ? 28 : 32)
            .background(fill,in:shape)
            .overlay {
                shape.fill(Color.primary.opacity(enabled ? feedback : 0))
                if kind == .secondary { shape.strokeBorder(Palette.rule,lineWidth:1) }
            }
            .contentShape(shape)
            .contentShape(.focusEffect,shape)
            .opacity(enabled ? 1 : 0.48)
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .timingCurve(0.22,1,0.36,1,duration:0.14),value:hovering)
    }
}

struct Keycaps: View {
    let keys: String
    var body: some View {
        HStack(spacing:4) {
            ForEach(keys.split(separator:" "),id:\.self) { key in
                Text(String(key))
                    .font(.system(size:12,weight:.medium)).foregroundStyle(Palette.secondary)
                    .padding(.horizontal,4).frame(minWidth:20,minHeight:20)
                    .paperPanel(radius:4)
            }
        }.accessibilityElement(children:.ignore).accessibilityLabel(keys)
    }
}

struct LanguagePair: View {
    var body: some View {
        HStack(spacing:8) {
            Text("英语")
            Image(systemName:"arrow.right").foregroundStyle(Palette.muted)
            Text("简体中文")
        }
        .font(.system(size:13,weight:.medium)).foregroundStyle(Palette.secondary)
        .accessibilityElement(children:.ignore).accessibilityLabel("英语译为简体中文")
    }
}
