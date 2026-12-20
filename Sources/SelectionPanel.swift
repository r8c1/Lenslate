import SwiftUI
import Translation

// NSHostingView consumes clicks on the SwiftUI header before AppKit can
// treat them as window-background drags. Keep the buttons outside this view.
struct SelectionDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds,cursor:.openHand) }
        override func mouseDown(with event:NSEvent) {
            window?.performDrag(with:event)
        }
    }

    func makeNSView(context:Context) -> DragView { DragView() }
    func updateNSView(_ view:DragView,context:Context) {}
}

struct SelectionContent: View {
    @ObservedObject var card: SelectionCard

    private var word: Bool {
        guard let text = card.result?.reading.selectionText?.trimmingCharacters(in:.whitespacesAndNewlines)
        else { return false }
        return text.count <= 38 && !text.contains(where:\.isWhitespace)
    }

    var body: some View {
        VStack(alignment:.leading,spacing:11) {
            HStack(spacing:8) {
                HStack(spacing:8) {
                    Image(systemName:"text.cursor").foregroundStyle(teal)
                    Text("划词翻译").font(.system(size:13,weight:.semibold))
                    Text(card.engine.rawValue).font(.system(size:11,weight:.medium)).foregroundStyle(.secondary)
                    Spacer(minLength:0)
                }
                .frame(minHeight:20)
                .overlay {
                    SelectionDragArea()
                        .padding(EdgeInsets(top:-14,leading:-17,bottom:-10,trailing:0))
                        .help("拖动标题栏移动浮窗\n" + card.destination)
                }
                if card.canCopy {
                    Button { card.command?(.pin) } label: {
                        Image(systemName:card.pinned ? "pin.fill" : "pin")
                            .foregroundStyle(card.pinned ? teal : Color.secondary)
                    }.disabled(card.pinned).help(card.pinned ? "已固定，拖动标题栏可移动" : "固定译文  P")
                }
                Button { card.command?(.close) } label: {
                    Image(systemName:"xmark").frame(width:20,height:20)
                }.help("关闭  Esc").keyboardShortcut(.cancelAction)
            }.buttonStyle(.plain)
            Divider()
            if case .problem(let error) = card.phase {
                problem(error)
            } else {
                if card.phase == .confirm {
                    VStack(alignment:.leading,spacing:4) {
                        Text("确认将下方选中文字发送至").font(.callout).foregroundStyle(.secondary)
                        Text(verbatim:card.destination).font(.system(size:12,weight:.medium,design:.monospaced))
                            .textSelection(.enabled).help(card.destination)
                    }
                }
                ScrollView {
                    VStack(alignment:.leading,spacing:14) {
                        if let result = card.result {
                            ForEach(result.reading.segments.indices,id:\.self) { id in
                                paragraph(result,id:id)
                            }
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,6)
                }
                if card.phase == .translating {
                    HStack(spacing:7) {
                        ProgressView().controlSize(.small)
                        Text(card.result?.draftIDs.isEmpty == false ? "已显示初译，等待终译…" : "正在翻译…")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                } else if case .failed(let message) = card.phase {
                    Text(message).font(.callout).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
                }
                Divider()
                HStack(spacing:10) {
                    if card.long {
                        Button(card.expanded ? "收起" : "展开") { card.command?(.expand) }
                            .buttonStyle(.plain).foregroundStyle(teal)
                    }
                    Spacer()
                    if card.phase == .confirm {
                        Button("取消") { card.command?(.close) }
                        Button("确认并翻译") { card.command?(.confirm) }.buttonStyle(.borderedProminent)
                    } else if card.canCopy {
                        ForEach(CopyKind.allCases,id:\.self) { kind in
                            Button(copyTitle(kind)) { card.copy(kind) }
                                .disabled(kind == .target && !card.hasTranslation)
                        }
                    } else {
                        Button("取消") { card.command?(.close) }
                    }
                }.controlSize(.regular)
            }
        }
        .padding(.horizontal,17).padding(.vertical,14)
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .background(Color(nsColor:.windowBackgroundColor))
        .tint(teal)
    }

    private func copyTitle(_ kind:CopyKind) -> String {
        if card.copied == kind { return "已复制" }
        if kind == .target, let r = card.result,
           r.translations.count < r.reading.segments.count - r.reading.verbatim.count { return "部分译文" }
        return "复制"+kind.rawValue
    }

    private func paragraph(_ result:Typesetter,id:Int) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(verbatim:result.reading.segments[id].text)
                .font(.system(size:word ? 20 : 14,weight:word ? .semibold : .regular))
                .foregroundStyle(word ? Color.primary : Color.secondary)
            if let translated = result.translations[id] {
                Text(verbatim:translated).font(.system(size:word ? 19 : 16,weight:.medium))
                    .foregroundStyle(Color(nsColor:.labelColor)).lineSpacing(3)
            }
            if result.draftIDs.contains(id) {
                Text("Apple 初译").font(.caption).foregroundStyle(.secondary)
            } else if result.reading.verbatim.contains(id) {
                Text("保留原文").font(.caption).foregroundStyle(.secondary)
            } else if card.canCopy && result.translations[id] == nil {
                Text("本段未译").font(.caption).foregroundStyle(.orange)
            }
        }.fixedSize(horizontal:false,vertical:true)
    }

    @ViewBuilder private func problem(_ reason:SelectionFailure) -> some View {
        VStack(alignment:.leading,spacing:8) {
            if reason == .permission {
                Text("仅在你主动划词时读取选中文字，不需要录屏权限。")
                    .font(.system(size:14,weight:.medium))
            }
            Text(reason.message).foregroundStyle(.secondary).lineSpacing(3)
        }.fixedSize(horizontal:false,vertical:true)
        Spacer(minLength:0)
        HStack {
            Spacer()
            if reason == .permission {
                Button("稍后") { card.command?(.close) }
                Button("打开辅助功能设置") { card.command?(.settings) }.buttonStyle(.borderedProminent)
            } else if reason.offersCapture {
                Button("手动框选") { card.command?(.capture) }.buttonStyle(.borderedProminent)
            } else if reason == .language {
                Button("前往首页") { card.command?(.home) }.buttonStyle(.borderedProminent)
            } else {
                Button("知道了") { card.command?(.close) }
            }
        }
    }
}

@MainActor final class SelectionPanel: NSPanel, NSWindowDelegate {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    let card: SelectionCard
    private var sessionHost: NSView?
    private var userMoved = false
    weak var otherPanel: SelectionPanel?

    init(card:SelectionCard) {
        self.card = card
        super.init(contentRect:CGRect(x:0,y:0,width:400,height:218),
                   styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        title = "译镜 · 划词翻译"
        level = .floating
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        delegate = self
        isOpaque = false
        hasShadow = true
        backgroundColor = .clear
        animationBehavior = .none
        let host = NSHostingView(rootView:SelectionContent(card:card))
        host.sizingOptions = []
        host.wantsLayer = true
        host.layer?.cornerRadius = 16
        host.layer?.masksToBounds = true
        contentView = host
    }

    // Let AppKit place the window during a drag. Subsequent translations and
    // size changes should keep the title where the user left it.
    func windowWillMove(_ notification:Notification) { userMoved = true }

    func resize() {
        guard let anchor = card.anchor else { return }
        let height: CGFloat
        switch card.phase {
        case .problem(let reason): height = reason == .permission ? 232 : 170
        case .confirm: height = card.expanded ? 460 : card.long ? 294 : 248
        case .failed: height = card.expanded ? 520 : 306
        case .finished:
            let short = (card.result?.reading.selectionText?.count ?? 0) <= 42 &&
                (card.result?.translations.values.first?.count ?? 0) <= 22
            height = card.expanded ? 460 : card.long ? 308 : short ? 176 : 218
        default: height = card.long ? 308 : 218
        }
        let size = CGSize(width:card.expanded ? 528 : 400,height:height)
        var next = anchor.frame(size:size,avoiding:otherPanel?.frame)
        if card.pinned || userMoved, let screen = screen ?? NSScreen.main {
            let safe = screen.visibleFrame.insetBy(dx:8,dy:8)
            next.size = CGSize(width:min(size.width,safe.width),height:min(size.height,safe.height))
            next.origin = CGPoint(x:max(safe.minX,min(frame.minX,safe.maxX-next.width)),
                                  y:max(safe.minY,min(frame.maxY-next.height,safe.maxY-next.height)))
        }
        if next != frame { setFrame(next,display:true) }
    }

    func attachSession(_ work:@escaping (TranslationSession) async -> Void) {
        let host = NSHostingView(rootView:SessionHost(work:work))
        host.frame = CGRect(x:0,y:0,width:1,height:1)
        contentView?.addSubview(host)
        sessionHost = host
    }
    func removeSession() { sessionHost?.removeFromSuperview(); sessionHost = nil }

    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        if card.canCopy, event.keyCode == 8, event.modifierFlags.contains(.command) {
            card.copy(event.modifierFlags.contains(.option) ? .both :
                      event.modifierFlags.contains(.shift) ? .source : .target)
            return true
        }
        return super.performKeyEquivalent(with:event)
    }
    override func keyDown(with event:NSEvent) {
        if event.keyCode == 53 { card.command?(.close) }
        else if event.keyCode == 35 && !event.isARepeat && card.canCopy { card.command?(.pin) }
        else { super.keyDown(with:event) }
    }
    override func cancelOperation(_ sender:Any?) { card.command?(.close) }
    func dismiss() {
        removeSession()
        orderOut(nil)
        contentView = nil
    }
}
