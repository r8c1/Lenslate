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

struct SwapLanguages: View {
    @ObservedObject var app:AppModel

    var body: some View {
        Button { app.select(app.direction.reversed) } label: {
            Image(systemName:"arrow.left.arrow.right").font(.system(size:16))
        }
        .buttonStyle(LensButton(.quiet,compact:true)).disabled(app.downloading)
        .help("交换原文和译文语言").accessibilityLabel("交换原文和译文语言")
    }
}

struct LanguageMenu: View {
    @ObservedObject var app:AppModel
    let source:Bool
    @LocalState private var open = false

    var body: some View {
        let title = source ? "原文语言" : "译文语言"
        let selected = source ? app.direction.source : app.direction.target
        Button { open = true } label: {
            HStack(spacing:6) {
                Text(selected.name).font(.system(size:14,weight:.medium)).foregroundStyle(Palette.ink).lineLimit(1)
                Image(systemName:"chevron.down").imageScale(.small).foregroundStyle(Palette.muted)
            }
        }
        .buttonStyle(LensButton(.quiet,compact:true)).disabled(app.downloading)
        .accessibilityLabel(title).accessibilityValue(selected.name).help("选择"+title+" · "+selected.name)
        .popover(isPresented:$open,arrowEdge:.bottom) {
            LanguageList(app:app,source:source) { open = false }
        }
        .onChange(of:app.inputFocusID) { open = false }
    }
}

struct LanguageList: View {
    @ObservedObject var app:AppModel
    let source:Bool
    let close:() -> Void
    @LocalState private var query = ""
    @FocusState private var typing:Bool
    private var title:String { source ? "原文语言" : "译文语言" }

    var body: some View {
        let matches = app.languages.filter { $0.matches(query) }
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text(title).font(.system(size:14,weight:.semibold))
                Spacer()
                Text(app.route.engine.rawValue).foregroundStyle(Palette.secondary)
            }.padding(.horizontal,6)
            TextField("搜索语言名称或代码",text:$query)
                .textFieldStyle(.roundedBorder).controlSize(.large).focused($typing)
                .onSubmit { if let first = matches.first { choose(first) } }
                .padding(.horizontal,4)
            Divider()
            if matches.isEmpty {
                VStack(spacing:10) {
                    if app.loadingLanguages {
                        ProgressView().controlSize(.small)
                    } else if app.languages.isEmpty {
                        Text("未能获取系统语言列表")
                        Button("重新加载") { Task { await app.loadLanguages() } }
                    } else {
                        Text("当前引擎没有匹配的语言")
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity).foregroundStyle(Palette.secondary)
            } else {
                ScrollView {
                    LazyVStack(spacing:2) {
                        ForEach(matches,id:\.self) { language in
                            row(language)
                        }
                    }
                }.id(query)
            }
        }
        .padding(12).frame(width:310,height:410)
        .foregroundStyle(Palette.ink).tint(Palette.accent).background(Palette.background)
        .onAppear { typing = true }
        .onExitCommand { close() }
    }

    private func direction(_ language:TextLanguage) -> TranslationDirection {
        source ? app.direction.choosingSource(language) : app.direction.choosingTarget(language)
    }
    private func choose(_ language:TextLanguage) {
        app.select(direction(language))
        close()
    }

    private func row(_ language:TextLanguage) -> some View {
        let pair = direction(language)
        let selected = pair == app.direction
        let swaps = source ? pair.target != app.direction.target : pair.source != app.direction.source
        return Button { choose(language) } label: {
            HStack(spacing:8) {
                Image(systemName:"checkmark").foregroundStyle(Palette.accent).opacity(selected ? 1 : 0)
                    .frame(width:12)
                VStack(alignment:.leading,spacing:2) {
                    Text(language.name).font(.system(size:13,weight:.medium))
                    Text(language.nativeName).font(.system(size:11)).foregroundStyle(Palette.muted)
                }.lineLimit(1)
                Spacer(minLength:2)
                if swaps { Image(systemName:"arrow.left.arrow.right").foregroundStyle(Palette.secondary) }
                if source && OCR.identifier(language) == nil {
                    Text("不可框选").foregroundStyle(Palette.muted)
                }
                if app.route.engine == .apple {
                    switch app.availability[pair] {
                    case .installed: Text("已安装").foregroundStyle(Palette.accent)
                    case .supported: Label("需下载",systemImage:"arrow.down.circle").foregroundStyle(Palette.secondary)
                    case .unsupported: Text("暂不支持").foregroundStyle(Palette.warning)
                    default: EmptyView()
                    }
                }
            }.font(.system(size:11)).frame(height:44).contentShape(Rectangle())
        }
        .buttonStyle(LanguageRowStyle(selected:selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(pair.title)
    }
}

private struct LanguageRowStyle: ButtonStyle {
    let selected:Bool
    @LocalState private var hovered = false
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.padding(.horizontal,8)
            .background(Palette.accent.opacity(configuration.isPressed ? 0.18 : hovered ? 0.12 : selected ? 0.08 : 0),
                        in:RoundedRectangle(cornerRadius:7))
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}
