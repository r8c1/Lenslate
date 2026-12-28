import AppKit

enum Mode: String, CaseIterable {
    case bilingual = "双语对照", replace = "仅译文"
    var next: Mode { self == .bilingual ? .replace : .bilingual }
}

// A small, immutable RGB copy used to sample the background and check blank space.
struct Pixels {
    let width: Int, height: Int
    let scaleX: CGFloat, scaleY: CGFloat
    private let bytes: [UInt8]

    init?(_ image: CGImage, size: CGSize) {
        let w = min(image.width, Int(ceil(size.width * 1.5)))
        let h = min(image.height, Int(ceil(size.height * 1.5)))
        guard w > 0, h > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: w*h*4)
        let ok = buf.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: w*4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        width = w; height = h; scaleX = CGFloat(w)/size.width; scaleY = CGFloat(h)/size.height
        bytes = buf
    }
    func samples(_ r: CGRect, step: Int, _ visit: (Int, Int, Int) -> Void) {
        let x1 = max(0, Int(r.minX*scaleX)), x2 = min(width, Int(ceil(r.maxX*scaleX)))
        let y1 = max(0, Int(r.minY*scaleY)), y2 = min(height, Int(ceil(r.maxY*scaleY)))
        for y in stride(from: y1, to: y2, by: step) {
            for x in stride(from: x1, to: x2, by: step) {
                let index = (y*width+x)*4
                visit(Int(bytes[index]), Int(bytes[index+1]), Int(bytes[index+2]))
            }
        }
    }
    func background(_ rect: CGRect) -> NSColor {
        var bins: [Int: (Int, Int, Int, Int)] = [:]
        let stride = max(1, Int(sqrt(rect.width * rect.height / 800)))
        samples(rect, step: stride) { r,g,b in
            let key = (r >> 4)*256 + (g >> 4)*16 + (b >> 4)
            let v = bins[key] ?? (0,0,0,0)
            bins[key] = (v.0+1, v.1+r, v.2+g, v.3+b)
        }
        guard let v = bins.values.max(by: { $0.0 < $1.0 }) else { return NSColor(hex:0xFFFFFF) }
        let divisor = CGFloat(v.0)*255
        return NSColor(srgbRed: CGFloat(v.1)/divisor, green: CGFloat(v.2)/divisor, blue: CGFloat(v.3)/divisor, alpha: 1)
    }
    func isBlank(_ r: CGRect, around color: NSColor) -> Bool {
        let rgb = (Int(color.redComponent*255), Int(color.greenComponent*255), Int(color.blueComponent*255))
        var total = 0, different = 0
        samples(r, step: 1) { r,g,b in
            total += 1
            if abs(r-rgb.0) + abs(g-rgb.1) + abs(b-rgb.2) > 60 { different += 1 }
        }
        return total > 0 && different * 150 < total
    }

    // A flat-looking space can still cross from a sidebar into another pane.
    // Check for a sudden step, allowing slow changes across gradient backgrounds.
    func crossesDivider(_ box: CGRect) -> Bool {
        guard box.width > 5 else { return false }
        var previous: (Int,Int,Int)?
        for x in stride(from:box.minX+1, to:box.maxX, by:CGFloat(2)) {
            var r = 0, g = 0, b = 0, n = 0
            samples(CGRect(x:x,y:box.minY,width:1,height:box.height),step:2) { a,c,d in
                r += a; g += c; b += d; n += 1
            }
            guard n > 0 else { continue }
            r /= n; g /= n; b /= n
            if let p = previous, abs(r-p.0)+abs(g-p.1)+abs(b-p.2) > 15 { return true }
            previous = (r,g,b)
        }
        return false
    }
}


// Erase only the old lines. Gaps, margins, ragged right edges and the space
// occupied solely by the new text stay transparent, even after reflow.
struct LineRepair {
    let rect: CGRect
    let gradient: NSGradient?
    let color: NSColor

    init(rect: CGRect, pixels: Pixels?, base: NSColor) {
        self.rect = rect
        guard let pixels else { color = base; gradient = nil; return }
        let pieces = max(1, Int(ceil(rect.width / 22)))
        let step = rect.width / CGFloat(pieces)
        let samples = (0...pieces).map { index -> NSColor in
            let x = rect.minX + CGFloat(index)*step
            let r = CGRect(x:x-step*0.65,y:rect.minY,width:step*1.30,height:rect.height)
            let c = pixels.background(r.intersection(rect))
            // A narrow area of bold ink can dominate an individual sample.
            let delta = abs(c.redComponent-base.redComponent) + abs(c.greenComponent-base.greenComponent) +
                        abs(c.blueComponent-base.blueComponent)
            return delta < 0.65 ? c : base
        }
        color = samples[0]
        gradient = samples.dropFirst().allSatisfy { $0 == samples[0] } ? nil : NSGradient(colors:samples)
    }
    func draw() {
        if let gradient { gradient.draw(in:rect,angle:0) }
        else { color.setFill(); rect.fill() }
    }
}

struct TextRun {
    let value: NSAttributedString
    let box: CGRect
    static let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    static func make(_ text: String, color: NSColor, size: CGFloat, width: CGFloat, at point: CGPoint,
                     original: Bool = false, spacing: CGFloat = 0) -> TextRun {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        style.lineSpacing = spacing
        let value = NSAttributedString(string:text, attributes:[
            .font:NSFont.systemFont(ofSize:size,weight:original ? .regular : .medium),
            .foregroundColor:color,.paragraphStyle:style
        ])
        let measured = value.boundingRect(with:NSSize(width:width,height:100000),options:options)
        return TextRun(value:value,box:CGRect(origin:point,size:CGSize(width:width,height:ceil(measured.height))))
    }
    func moved(y: CGFloat) -> TextRun {
        TextRun(value:value,box:box.offsetBy(dx:0,dy:y-box.minY))
    }
}

struct Paint {
    var segmentID = -1
    let mask: CGRect?
    let fill: NSColor
    let runs: [TextRun]
    var repairs: [LineRepair] = []
    var bounds: CGRect { runs.reduce(mask ?? CGRect.null) { $0.union($1.box) } }
    func draw() {
        for r in repairs { r.draw() }
        for run in runs {
            run.value.draw(with:run.box,options:TextRun.options)
        }
    }
}

struct Typesetter {
    let reading: Reading
    var translations: [Int: String]
    var draftIDs = Set<Int>()
    var failures = [Int:String]()
    var routeID: UUID?

    func plan(_ mode: Mode) -> [Paint] {
        var layout = PageLayout()
        return layout.update(self,mode:mode)
    }
}

// One instance per capture. Once a paragraph has been placed, a slower
// neighbor cannot displace it. Switching modes reuses both sets of positions.
struct PageLayout {
    private var finished: [Mode:[Int:String]] = [:]
    private var placed: [Mode:[Int:Paint]] = [:]
    private var obstacles: [CGRect] = []
    mutating func update(_ typesetter: Typesetter, mode: Mode) -> [Paint] {
        let reading = typesetter.reading
        if obstacles.isEmpty { obstacles = reading.segments.map(\.rect) + reading.otherText }
        // Invalidate only the paragraphs whose draft changed. A longer final
        // translation must not compete with its own old position for space.
        for (i,old) in finished[mode] ?? [:] where typesetter.translations[i] != old {
            finished[mode]?[i] = nil
            placed[mode]?[i] = nil
        }
        for (i,segment) in reading.segments.enumerated() {
            guard let translation = typesetter.translations[i], !translation.isEmpty,
                  finished[mode]?[i] == nil else { continue }
            finished[mode,default:[:]][i] = translation
            let context = LayoutContext(reading:reading,segment:segment,
                neighbors:obstacles.enumerated().compactMap { $0.offset == i ? nil : $0.element },
                occupied:placed[mode,default:[:]].values.map(\.bounds))
            if var item = context.layout(translation,mode:mode) {
                item.segmentID = i
                placed[mode,default:[:]][i] = item
            }
        }
        return reading.segments.indices.compactMap { placed[mode]?[$0] }
    }
}

private struct LayoutContext {
    let reading: Reading
    let segment: Paragraph
    let neighbors: [CGRect]
    let occupied: [CGRect]
    let base: NSColor
    let fg: NSColor
    let accent: NSColor
    let font: CGFloat

    var src: CGRect { segment.rect }
    var multi: Bool { segment.lines.count > 1 }
    init(reading:Reading, segment:Paragraph, neighbors:[CGRect], occupied:[CGRect]) {
        self.reading = reading
        self.segment = segment
        self.neighbors = neighbors
        self.occupied = occupied
        let b = (reading.pixels?.background(segment.lines[0].rect) ?? .white).usingColorSpace(.sRGB)!
        base = b
        let lightness = b.redComponent*0.299+b.greenComponent*0.587+b.blueComponent*0.114
        fg = NSColor(hex:lightness < 0.5 ? 0xF3F7FC : 0x152537)
        switch lightness {
        case ..<0.32: accent = NSColor(hex:0x7CE6CC)
        case ..<0.5: accent = NSColor(hex:0xE4FFFA)
        case ..<0.77: accent = NSColor(hex:0x002F2E)
        default: accent = NSColor(hex:0x00635B)
        }
        // Vision's box heights vary notably between capital letters, descenders
        // and punctuation. Estimate the source size from the line advance too.
        let sample = segment.lines.max { $0.text.count < $1.text.count } ?? TextLine(text:"",rect:.zero)
        let width = (sample.text as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:14, weight:.medium)]).width
        let estimate = sample.rect.width * 14 / max(width,1)
        let optical = segment.lineHeight * 0.88
        font = min(48,max(12,min(estimate, optical*1.08).rounded()))
    }
    func clear(_ box: CGRect, margin:CGFloat = 0) -> Bool {
        guard box.width >= 1,box.height >= 1,reading.bounds.contains(box) else { return false }
        let check = box.insetBy(dx:-margin,dy:-margin)
        return !neighbors.contains { $0.intersects(check) } && !occupied.contains { $0.intersects(check) }
    }
    func blank(_ r: CGRect) -> Bool {
        reading.pixels?.isBlank(r,around:base) ?? true
    }
    func free(_ r: CGRect) -> Bool {
        clear(r,margin:1) && blank(r)
    }
    func layout(_ translation: String, mode: Mode) -> Paint? {
        guard src.width >= 5, reading.bounds.intersects(src) else { return nil }
        if mode == .bilingual, let inline = insert(translation) {
            return Paint(mask:nil,fill:base,runs:[inline])
        }
        guard let cell = textCell() else { return nil }
        // Never erase a graphic or a neighboring column in a ragged paragraph.
        if multi, reading.pixels != nil, !isTextBlock() { return nil }
        var runs: [TextRun] = []
        if mode == .bilingual { runs = paired(translation,in:cell) }
        if runs.isEmpty {
            for z in stride(from:font,through:CGFloat(10),by:-1) where cell.width >= z {
                let value = TextRun.make(translation,color:fg,size:z,width:cell.width,at:cell.origin)
                guard value.box.height <= cell.height else { continue }
                let y = max(cell.minY,min(cell.maxY-value.box.height,src.midY-value.box.height/2))
                runs = [value.moved(y:y)]
                break
            }
        }
        guard !runs.isEmpty else { return nil }
        let repairs = segment.lines.map {
            LineRepair(rect:$0.rect.insetBy(dx:-1.4,dy:-1.5).intersection(cell),pixels:reading.pixels,base:base)
        }
        return Paint(mask:repairs.reduce(CGRect.null){$0.union($1.rect)},fill:base,runs:runs,repairs:repairs)
    }

    // An isolated control or title reads better on one line. For body prose,
    // leave a small gap to the next original paragraph and prefer a full line.
    private func insert(_ text: String) -> TextRun? {
        let compact = reading.direction.source.compact
        let isLabel = !multi && (compact ?
            segment.text.count <= 12 && !"。！？".contains(segment.text.last ?? "。") :
            segment.text.count <= 28 || (reading.direction.source.code == "en" && InterfaceEnglish.lookup(segment) != nil))
        let normalWidth = src.width+min(multi ? 6 : 80,src.width*0.34)
        let available = reading.size.width-src.minX
        // Try a wider line before reducing the font. The entire run must
        // still be clear of glyphs, dividers and adjacent columns.
        let expandedWidth = compact ? src.width + min(240,src.width*1.25) : normalWidth
        let initial = min(font, isLabel ? 17 : 22)
        for z in stride(from:initial,through:max(11,initial-4),by:-1) {
            let attr: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:z,weight:.medium)]
            let natural = ceil((text as NSString).size(withAttributes:attr).width)+2
            let right = CGPoint(x:src.maxX+max(8,z*0.62),y:src.minY)
            let under = CGPoint(x:src.minX,y:src.maxY+max(2,z*0.16))
            for side in (isLabel ? [true,false] : [false,true]) {
                let origin = side ? right : under
                let width = side ? natural : min(natural,normalWidth,available)
                let wide = min(natural,expandedWidth,available)
                if !side, wide > width {
                    let run = TextRun.make(text,color:accent,size:z,width:wide,at:origin,spacing:1)
                    if clear(run.box,margin:max(3,z*0.33)), blank(run.box),
                       reading.pixels?.crossesDivider(run.box) != true { return run }
                }
                guard width >= z, origin.x + width <= reading.size.width + 0.01,
                      origin.y + z <= reading.size.height else { continue }
                var run = TextRun.make(text,color:accent,size:z,width:width,at:origin,spacing:1)
                if side {
                    guard run.box.height < z*1.85 else { continue }
                    run = run.moved(y:max(0,src.midY-run.box.height/2))
                    // A translation must not jump across a divider, icon or neighboring label.
                    let track = CGRect(x:src.maxX+1,y:run.box.minY,width:run.box.maxX-src.maxX-1,height:run.box.height)
                    guard free(track),reading.pixels?.crossesDivider(track) != true else { continue }
                } else {
                    guard clear(run.box,margin:max(3,z*0.33)),blank(run.box) else { continue }
                }
                return run
            }
        }
        return nil
    }

    // Share the inter-paragraph spaces, reserving the lower third for the
    // next block. Never allocate a gap twice when a partial translation arrives.
    private func textCell() -> CGRect? {
        let initial = src.insetBy(dx:-1.4,dy:-1.5).intersection(reading.bounds)
        var cell = clear(initial) ? initial : src
        guard clear(cell) else { return nil }
        let above = neighbors.filter { $0.maxY <= src.minY && $0.minX < cell.maxX && $0.maxX > cell.minX }
            .map(\.maxY).max()
        let below = neighbors.filter { $0.minY >= src.maxY && $0.minX < cell.maxX && $0.maxX > cell.minX }
            .map(\.minY).min()
        let allowedTop = above.map { max(0,(src.minY-$0)*0.32-1.5) } ?? src.minY
        let allowedBottom = below.map { max(0,($0-src.maxY)*0.68-2) } ?? (reading.size.height-src.maxY)
        let top = min(multi ? 7 : 3,allowedTop)
        let bottom = min(multi ? font*2.1 : font*1.4,allowedBottom)
        if top > 1.5 {
            let gap = CGRect(x:cell.minX,y:src.minY-top,width:cell.width,height:top-1)
            if free(gap) { cell = cell.union(gap) }
        }
        if bottom > 1.5 {
            for h in [bottom,bottom*0.6,bottom*0.3] where h > 1.5 {
                let gap = CGRect(x:cell.minX,y:src.maxY+1,width:cell.width,height:h-1)
                if free(gap) { cell = cell.union(gap); break }
            }
        }
        let rightEdge = neighbors.filter { $0.minX >= src.maxX && $0.minY < cell.maxY && $0.maxY > cell.minY }
            .map(\.minX).min() ?? reading.size.width
        let normal = min(multi ? 14 : 72,src.width*0.5)
        let widths = reading.direction.source.compact ? [min(240,src.width*1.25),normal] : [normal]
        for width in widths {
            let room = min(rightEdge-src.maxX-4,width)
            guard room > 3 else { continue }
            let gap = CGRect(x:src.maxX+1,y:cell.minY,width:room-1,height:cell.height)
            if free(gap), reading.pixels?.crossesDivider(gap) != true { cell = cell.union(gap); break }
        }
        return clear(cell) ? cell : src
    }

    private func isTextBlock() -> Bool {
        for line in segment.lines {
            let tail = CGRect(x:line.rect.maxX+2,y:line.rect.minY,width:src.maxX-line.rect.maxX-2,height:line.rect.height)
            if tail.width > 9 && !blank(tail) { return false }
        }
        return true
    }

    private func paired(_ translation:String,in cell:CGRect) -> [TextRun] {
        if !multi, cell.width > 50, cell.height < 34 {
            // One-line actions can keep both labels by sharing a small cell.
            for z in stride(from:min(font,15),through:CGFloat(11),by:-0.5) {
                let w = ceil((segment.text as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:z)]).width)+1
                let other = cell.width-w-6
                guard other >= z else { continue }
                let a = TextRun.make(segment.text,color:fg,size:z,width:w,at:cell.origin,original:true)
                let pt = CGPoint(x:cell.minX+w+6,y:cell.minY)
                let b = TextRun.make(translation,color:accent,size:z,width:other,at:pt)
                guard max(a.box.height,b.box.height) <= min(cell.height,z*1.75) else { continue }
                return [a,b].map { $0.moved(y:max(cell.minY,min(cell.maxY-$0.box.height,src.midY-$0.box.height/2))) }
            }
        }
        guard cell.height >= 26,cell.width >= 40 else { return [] }
        let start = min(28,max(font,12))
        for z in stride(from:start,through:CGFloat(11),by:-0.5) {
            let lineGap:CGFloat = z >= 13 ? 1 : 0
            let a = TextRun.make(segment.text,color:fg,size:z,width:cell.width,at:cell.origin,original:true,spacing:lineGap)
            let gap: CGFloat = z >= 12 ? 3 : 2
            if a.box.height + gap + 12 > cell.height { continue }
            let b = TextRun.make(translation,color:accent,size:max(11,z-0.5),width:cell.width,at:cell.origin,spacing:lineGap)
            let height = a.box.height+gap+b.box.height
            guard height <= cell.height else { continue }
            let y = max(cell.minY,min(cell.maxY-height,src.minY))
            return [a.moved(y:y),b.moved(y:y+a.box.height+gap)]
        }
        return []
    }
}
