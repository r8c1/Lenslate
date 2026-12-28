import AppKit

// Split at a gutter, or first remove isolated full-width headings and captions.
// Keep the original OCR indices for placement even when reading by column.
extension Reading {
    var columns: [[Int]] {
        if selectionText != nil { return [Array(segments.indices)] }
        let rtl = direction.source.rightToLeft
        let boxes = segments.map(\.rect)
        func divide(_ indices:[Int], depth:Int) -> [[Int]] {
            let order = indices.sorted {
                let a = boxes[$0], b = boxes[$1]
                if a.minY != b.minY { return a.minY < b.minY }
                return rtl ? a.maxX > b.maxX : a.minX < b.minX
            }
            guard indices.count >= 4, depth < 3 else { return [order] }
            // A short table can have a one-line heading narrower than
            // its first column. Detect repeated cells before cutting a gutter.
            if let table = tableOrder(order,boxes:boxes) { return [table] }
            let horizontal = indices.sorted { boxes[$0].minX < boxes[$1].minX }
            var right = boxes[horizontal[0]].maxX, best: (cut:Int,width:CGFloat)?
            for i in 1..<horizontal.count {
                let box = boxes[horizontal[i]], gap = box.minX - right
                if i >= 2, horizontal.count-i >= 2, gap >= 14, gap > (best?.width ?? 0) {
                    best = (i,gap)
                }
                right = max(right,box.maxX)
            }
            func region(_ ids:[Int]) -> CGRect { ids.reduce(.null) { $0.union(boxes[$1]) } }
            guard let cut = best?.cut else {
                let page = region(indices)
                let dividers = order.filter { id in
                    let b = boxes[id]
                    return b.width >= page.width * 0.55 && b.minX < page.midX && b.maxX > page.midX &&
                        !order.contains { other in
                            other != id && boxes[other].minY < b.maxY && boxes[other].maxY > b.minY
                        }
                }
                guard !dividers.isEmpty, indices.count-dividers.count >= 4 else { return [order] }
                var parts = [[Int]](), start = 0, foundColumns = false
                func appendBody(_ end:Int) {
                    guard start < end else { return }
                    let body = divide(Array(order[start..<end]),depth:depth+1)
                    if body.count > 1 { foundColumns = true }
                    parts += body
                }
                let spans = Set(dividers)
                for (i,id) in order.enumerated() where spans.contains(id) {
                    appendBody(i)
                    parts.append([id])
                    start = i+1
                }
                appendBody(order.count)
                return foundColumns ? parts : [order]
            }
            let left = Array(horizontal.prefix(cut)), rightIDs = Array(horizontal.dropFirst(cut))
            let a = region(left), b = region(rightIDs)
            guard min(a.maxY,b.maxY) > max(a.minY,b.minY) else { return [order] }
            let first = rtl ? rightIDs : left
            let second = rtl ? left : rightIDs
            return divide(first,depth:depth+1) + divide(second,depth:depth+1)
        }
        return divide(Array(segments.indices),depth:0)
    }

    private func tableOrder(_ order:[Int],boxes:[CGRect]) -> [Int]? {
        var rows = [[Int]]()
        for id in order {
            guard segments[id].lines.count == 1 else { return nil }
            if let first = rows.last?.first, abs(boxes[id].midY-boxes[first].midY) < boxes[id].height*0.3 {
                rows[rows.count-1].append(id)
            } else { rows.append([id]) }
        }
        let title = rows.first?.count == 1 ? rows.removeFirst() : []
        guard rows.count >= 2, let width = rows.first?.count, width >= 2,
              rows.allSatisfy({ $0.count == width }) else { return nil }
        let grid = rows.map { row in row.sorted { boxes[$0].minX < boxes[$1].minX } }
        for row in grid {
            for (column,id) in row.enumerated() {
                let text = segments[id].text
                guard text.count <= 24 else { return nil }
                if rows.count == 2 {
                    guard !".?!。？！".contains(text.last ?? "."),
                          abs(boxes[grid[0][column]].minX-boxes[id].minX) <= 6 else { return nil }
                }
            }
        }
        return title + grid.flatMap { direction.source.rightToLeft ? Array($0.reversed()) : $0 }
    }
}

enum CopyKind: String, CaseIterable {
    case source = "原文", target = "译文", both = "双语"

    var shortcut: String {
        switch self {
        case .source: return "⇧⌘C"
        case .target: return "⌘C"
        case .both: return "⌥⌘C"
        }
    }
}

extension Typesetter {
    func text(for kind:CopyKind) -> String {
        if kind == .source, let value = reading.selectionText { return value }
        return reading.columns.flatMap { $0 }.compactMap { id -> String? in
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
            let size = NSSize(width:min(width,ceil(measured.width)+4)+24,height:min(available.height,ceil(measured.height)+16))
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
            card.layer?.backgroundColor = Palette.overlay.cgColor
            label.frame = card.bounds.insetBy(dx:12,dy:8)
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
    static let size = CGSize(width:416,height:38)
    var onCopy: ((CopyKind)->Bool)?
    var onPin: (() -> Void)?
    var onMode: (() -> Void)?
    var onClose: (() -> Void)?
    var onReview: (() -> Void)?
    private let detail = NSButton()
    var hasDetails: Bool { !detail.isHidden }
    var pinned = false
    var feedback: Task<Void,Never>?
    private var partial = false
    private var buttons = [NSButton]()
    init(pinned:Bool) {
        self.pinned = pinned
        super.init(frame:CGRect(origin:.zero,size:Self.size))
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.backgroundColor = Palette.overlay.cgColor
        appearance = NSAppearance(named:.darkAqua)
        var x:CGFloat = 8
        func add(_ title:String, _ width:CGFloat, _ help:String, symbol:String? = nil) {
            let b = NSButton(title:title,target:self,action:#selector(act(_:)))
            b.frame = NSRect(x:x,y:5,width:width,height:28)
            b.isBordered = false
            b.font = .systemFont(ofSize:12,weight:.medium)
            b.contentTintColor = NSColor(hex:buttons.count == 1 ? 0x7CE6CC : 0xF0F3F3)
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
        add("复制原文",72,"复制选区原文  ⇧⌘C")
        add("复制译文",72,"复制已有译文  ⌘C")
        add("复制双语",72,"逐段复制原文和译文  ⌥⌘C")
        let separator = NSBox(frame:NSRect(x:x+4,y:11,width:1,height:16))
        separator.boxType = .separator
        addSubview(separator)
        x += 8
        add("切换",68,"切换双语和仅译文  Tab",symbol:"arrow.left.arrow.right")
        add(pinned ? "已固定" : "固定",76,pinned ? "按住画面拖动，点关闭或按 Esc 退出" : "固定结果到浮窗  P",
            symbol:pinned ? "pin.fill" : "pin")
        buttons.last?.isEnabled = !pinned
        add("",32,"关闭  Esc",symbol:"xmark")
        detail.frame = CGRect(x:8,y:37,width:Self.size.width-16,height:28)
        detail.target = self
        detail.action = #selector(review)
        detail.isBordered = false
        detail.font = .systemFont(ofSize:12,weight:.medium)
        detail.contentTintColor = NSColor(hex:0xD4DDDF)
        detail.isHidden = true
        addSubview(detail)
    }
    @objc private func review() { onReview?() }
    func update(_ report:ReadingReport) {
        detail.isHidden = report.issues.isEmpty
        detail.title = report.summary + "    查看详情"
        detail.toolTip = "查看未显示的段落、原文和重试选项  D"
        setFrameSize(CGSize(width:Self.size.width,height:Self.size.height + (hasDetails ? 30 : 0)))
        buttons[1].isEnabled = report.translated > 0
        partial = report.translated < report.total
        resetTitles()
        for (index,kind) in CopyKind.allCases.enumerated() {
            let title = "复制"+kind.rawValue+"  "+kind.shortcut
            let help = title + (hasDetails ? "\n"+report.copyScope : "")
            buttons[index].toolTip = help
            buttons[index].setAccessibilityLabel(help)
        }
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
    private func resetTitles() {
        for (i,k) in CopyKind.allCases.enumerated() { buttons[i].title = "复制"+k.rawValue }
        if partial { buttons[1].title = "部分译文" }
    }
    func copySelection(_ kind:CopyKind) {
        feedback?.cancel()
        resetTitles()
        let b = buttons[CopyKind.allCases.firstIndex(of:kind)!]
        b.title = onCopy?(kind) == true ? (partial && kind == .target ? "已复制部分" : "已复制") : "复制失败"
        feedback = Task { @MainActor [weak self] in
            try? await Task.sleep(for:.seconds(1))
            if !Task.isCancelled { self?.resetTitles() }
        }
    }
}
