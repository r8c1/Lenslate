import AppKit

// Gaps spanning the entire selection divide newspaper-style columns.
// Keep the original OCR indices for placement even when reading by column.
extension Reading {
    var columns: [[Int]] {
        let boxes = segments.map(\.rect)
        func divide(_ indices:[Int], depth:Int) -> [[Int]] {
            let order = indices.sorted {
                let a = boxes[$0], b = boxes[$1]
                return a.minY == b.minY ? a.minX < b.minX : a.minY < b.minY
            }
            guard indices.count >= 4, depth < 3 else { return [order] }
            let horizontal = indices.sorted { boxes[$0].minX < boxes[$1].minX }
            var right = boxes[horizontal[0]].maxX, best: (cut:Int,width:CGFloat)?
            for i in 1..<horizontal.count {
                let box = boxes[horizontal[i]], gap = box.minX - right
                if i >= 2, horizontal.count-i >= 2, gap >= 14, gap > (best?.width ?? 0) {
                    best = (i,gap)
                }
                right = max(right,box.maxX)
            }
            guard let cut = best?.cut else { return [order] }
            let left = Array(horizontal.prefix(cut)), rightIDs = Array(horizontal.dropFirst(cut))
            func region(_ ids:[Int]) -> CGRect { ids.reduce(.null) { $0.union(boxes[$1]) } }
            let a = region(left), b = region(rightIDs)
            guard min(a.maxY,b.maxY) > max(a.minY,b.minY) else { return [order] }
            return divide(left,depth:depth+1) + divide(rightIDs,depth:depth+1)
        }
        return divide(Array(segments.indices),depth:0)
    }
}

enum CopyKind: String, CaseIterable {
    case source = "原文", target = "译文", both = "双语"
}

extension Typesetter {
    func text(for kind:CopyKind) -> String {
        reading.columns.flatMap { $0 }.compactMap { id -> String? in
            let source = reading.segments[id].text
            switch kind {
            case .source: return source
            case .target: return translations[id]
            case .both: return translations[id].map { source + "\n" + $0 } ?? source
            }
        }.joined(separator:"\n\n")
    }
    @MainActor func copy(_ kind:CopyKind, to board:NSPasteboard = .general) -> Bool {
        let value = text(for:kind)
        guard !value.isEmpty else { return false }
        board.clearContents()
        return board.setString(value,forType:.string)
    }
}

struct SavedRegion: Codable {
    let display: String
    let size: CGSize
    let rect: CGRect
    static let key = "lastSelection.v1"
    static func screenIdentifier(_ id:CGDirectDisplayID) -> String {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return "" }
        return CFUUIDCreateString(nil,uuid) as String
    }
    func matching(display id:String, size current:CGSize) -> CGRect? {
        guard !id.isEmpty, id == display, current == size, rect.width >= 12, rect.height >= 8,
              CGRect(origin:.zero,size:current).contains(rect) else { return nil }
        return rect
    }
    static func load(from defaults:UserDefaults = .standard) -> Self? {
        guard let data = defaults.data(forKey:key) else { return nil }
        return try? JSONDecoder().decode(Self.self,from:data)
    }
    func save(to defaults:UserDefaults = .standard) {
        guard !display.isEmpty, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data,forKey:Self.key)
    }
}

// The tooltip is a separate mouse-transparent window so even narrow pinned
// selections can show several lines of the source without clipping.
@MainActor
final class OriginalPreview {
    private var panel: NSPanel?
    private var work: Task<Void,Never>?
    private var current: String?

    static func hit(at point:CGPoint, paints:[Paint], reading:Reading) -> String? {
        guard let paint = paints.first(where:{ $0.runs.last?.box.contains(point) == true }),
              reading.segments.indices.contains(paint.segmentID) else { return nil }
        return reading.segments[paint.segmentID].text
    }

    func show(_ text:String?, at point:CGPoint, in view:NSView) {
        guard let text else { hide(); return }
        guard current != text else { return }
        hide()
        current = text
        work = Task { @MainActor [weak self,weak view] in
            try? await Task.sleep(for:.milliseconds(220))
            guard !Task.isCancelled, let self, let view, let host = view.window, host.isVisible,
                  let screen = host.screen else { return }
            let available = screen.visibleFrame.insetBy(dx:8,dy:8)
            let label = NSTextField(wrappingLabelWithString:text)
            label.font = .systemFont(ofSize:14)
            label.textColor = .white
            label.maximumNumberOfLines = 0
            let width = min(440,available.width-28)
            let measured = label.cell!.cellSize(forBounds:CGRect(x:0,y:0,width:width,height:10000))
            let size = NSSize(width:min(width,ceil(measured.width)+4)+24,height:min(available.height,ceil(measured.height)+18))
            let cursor = host.convertPoint(toScreen:view.convert(point,to:nil))
            let x = max(available.minX,min(available.maxX-size.width,cursor.x-20))
            let y = cursor.y-size.height-22
            let frame = NSRect(origin:CGPoint(x:x,y:y < available.minY ? min(cursor.y+24,available.maxY-size.height) : y),size:size)
            let tip = NSPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            tip.level = NSWindow.Level(rawValue:host.level.rawValue+1)
            tip.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
            tip.hidesOnDeactivate = false
            tip.backgroundColor = .clear
            tip.isOpaque = false
            tip.hasShadow = true
            tip.ignoresMouseEvents = true
            tip.isReleasedWhenClosed = false
            let card = NSView(frame:CGRect(origin:.zero,size:size))
            card.wantsLayer = true
            card.layer?.cornerRadius = 10
            card.layer?.backgroundColor = NSColor(hex:0x162D36).cgColor
            label.frame = card.bounds.insetBy(dx:12,dy:9)
            card.addSubview(label)
            tip.contentView = card
            self.panel = tip
            tip.orderFrontRegardless()
        }
    }
    func hide() {
        work?.cancel(); work = nil; current = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

@MainActor
final class ResultBar: NSView {
    static let size = CGSize(width:414,height:38)
    var onCopy: ((CopyKind)->Bool)?
    var onPin: (() -> Void)?
    var onMode: (() -> Void)?
    var onClose: (() -> Void)?
    var pinned = false
    var feedback: Task<Void,Never>?
    private var buttons = [NSButton]()
    init(pinned:Bool) {
        self.pinned = pinned
        super.init(frame:CGRect(origin:.zero,size:Self.size))
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.backgroundColor = NSColor(hex:0x17323C).cgColor
        appearance = NSAppearance(named:.darkAqua)
        var x:CGFloat = 7
        func add(_ title:String, _ width:CGFloat, _ help:String, symbol:String? = nil) {
            let b = NSButton(title:title,target:self,action:#selector(act(_:)))
            b.frame = NSRect(x:x,y:4,width:width,height:30)
            b.isBordered = false
            b.font = .systemFont(ofSize:12,weight:.medium)
            b.contentTintColor = .white
            b.toolTip = help
            b.setAccessibilityLabel(help)
            b.tag = buttons.count
            if let symbol {
                b.image = NSImage(systemSymbolName:symbol,accessibilityDescription:help)
                b.imagePosition = .imageLeading
                b.imageHugsTitle = true
            }
            buttons.append(b)
            addSubview(b)
            x += width
        }
        add("复制原文",74,"复制选区原文  ⇧⌘C")
        add("复制译文",74,"复制全部译文  ⌘C")
        add("复制双语",74,"逐段复制原文和译文  ⌥⌘C")
        add("切换",67,"切换双语和仅译文  Tab",symbol:"arrow.left.arrow.right")
        add(pinned ? "已固定" : "固定",76,pinned ? "按住画面拖动，点关闭或按 Esc 退出" : "固定结果到浮窗  P",
            symbol:pinned ? "pin.fill" : "pin")
        buttons.last?.isEnabled = !pinned
        add("",35,"关闭  Esc",symbol:"xmark")
    }
    required init?(coder:NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    @objc private func act(_ sender:NSButton) {
        switch sender.tag {
        case 0...2: copySelection(CopyKind.allCases[sender.tag])
        case 3: onMode?()
        case 4: onPin?()
        default: onClose?()
        }
    }
    func copySelection(_ kind:CopyKind) {
        feedback?.cancel()
        for (i,k) in CopyKind.allCases.enumerated() { buttons[i].title = "复制"+k.rawValue }
        let b = buttons[CopyKind.allCases.firstIndex(of:kind)!]
        b.title = onCopy?(kind) == true ? "已复制" : "复制失败"
        feedback = Task { @MainActor [weak b] in
            try? await Task.sleep(for:.seconds(1))
            if !Task.isCancelled { b?.title = "复制"+kind.rawValue }
        }
    }
}
