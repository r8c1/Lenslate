import AppKit
import SwiftUI

enum Landscape {
    // A vector night sky for the local practice sheet.
    static func draw(in box: CGRect) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: box,xRadius: 12,yRadius:12).addClip()
        let transform = NSAffineTransform()
        transform.translateX(by: box.minX,yBy: box.minY)
        transform.scaleX(by: box.width/260, yBy:box.height/240)
        transform.concat()
        NSGradient(colors: [0x101D3F,0x205581,0x57A5B3,0xFDC99E].map(NSColor.init(hex:)))!
            .draw(from: .zero, to: CGPoint(x:0,y:202), options:[.drawsAfterEndingLocation])
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Int) {
            NSColor(hex:color).setFill()
            NSBezierPath(ovalIn:CGRect(x:x-r,y:y-r,width:2*r,height:2*r)).fill()
        }
        func path(_ pts: [(CGFloat,CGFloat)], _ color: Int, _ width: CGFloat = 0) {
            let p = NSBezierPath()
            for (i,pt) in pts.enumerated() {
                let q = CGPoint(x:pt.0,y:pt.1)
                if i == 0 { p.move(to:q) } else { p.line(to:q) }
            }
            NSColor(hex:color).set()
            if width == 0 { p.close(); p.fill() } else { p.lineWidth = width; p.stroke() }
        }
        for i in 0..<137 {
            let x = CGFloat((i*127+9)%260)
            let y = CGFloat((i*i*43+13*i+7)%145)
            dot(x,y,CGFloat(i%6)*0.115+0.29,0xCEE4FA)
        }
        dot(48,47,18,0xFFF0CE)
        dot(55,41,16.7,0x1C4168)
        let stars: [(CGFloat,CGFloat)] = [(92,113),(109,88),(128,78),(157,76),(173,49),(216,36),(226,62),(181,77),(157,76)]
        path(stars,0x92CCE4,0.85)
        for (x,y) in stars {
            dot(x,y,2.1,0xFFFFF6)
            path([(x-4,y),(x+4,y)],0xFFFFFA,0.62)
            path([(x,y-4),(x,y+4)],0xFFFFFA,0.62)
        }
        path([(0,150),(28,130),(45,145),(81,117),(115,154),(165,128),(188,147),(216,120),(260,146),(260,240),(0,240)],0x51879C)
        path([(56,137),(81,117),(98,136),(84,128),(80,132),(73,128)],0xC4DDE0)
        path([(0,159),(41,146),(102,181),(152,150),(192,166),(239,135),(260,150),(260,240),(0,240)],0x2B6376)
        path([(0,154),(35,166),(70,184),(134,194),(215,160),(260,159),(260,240),(0,240)],0x164255)
        path([(0,186),(66,192),(146,205),(205,178),(260,170),(260,240),(0,240)],0x0B283D)
        for j in 0..<48 {
            let x = CGFloat((j*71)%261)
            let y = 192 + (125-abs(x-125))*0.24
            let h = CGFloat(15+(j*13)%24)
            for k in 0..<3 {
                let a = CGFloat(4+k*2)
                let start = y-h+CGFloat(k)*h*0.24
                path([(x,start),(x-a,start+h*0.58),(x+a,start+h*0.58)],0x0B283D)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class PracticeView: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    var start: CGPoint?
    var rect = CGRect.zero
    var chosen = IndexSet() { didSet { pageLayout = PageLayout(); needsDisplay = true } }
    var mode: Mode = .bilingual {
        didSet {
            if oldValue != mode {
                original.hide()
                needsDisplay = true
                Task { @MainActor [weak self] in self?.updateReport() }
            }
        }
    }
    var peek = false { didSet { if peek { original.hide() }; needsDisplay = true } }
    let original = OriginalPreview()
    let review = ReadingReview()
    var onReport: ((ReadingReport?) -> Void)?
    private var finished = false
    private var timing = ""
    private var tracking: NSTrackingArea?
    private var hits = [Paint]()
    var onPin: (() -> Void)?
    var onToggle: (() -> Void)?
    var onChange: ((Bool) -> Void)?
    var livePractice = false
    var route = TranslationRoute.apple(.zhEn) {
        didSet {
            guard oldValue.id != route.id else { return }
            resetReading()
            pagePixels = nil
            peek = false; start = nil; rect = .zero
        }
    }
    var previewAvailable = false
    var onStatus: ((String) -> Void)?
    private(set) var trial: Task<Void,Never>?
    private var liveResult: Typesetter?
    private var pageLayout = PageLayout()
    private var pagePixels: Pixels?
    private var darkPaper = false
    var prefersDarkPaper = false {
        didSet { updatePaper() }
    }
    var example: Example = .sky {
        didSet {
            guard oldValue != example else { return }
            resetReading(); peek = false; start = nil; rect = .zero
            pagePixels = nil
        }
    }

    // Keep the backdrop and the pixel samples used for text repair together
    // for the duration of a drag or translation, even across a theme change.
    private func updatePaper() {
        guard darkPaper != prefersDarkPaper, start == nil, chosen.isEmpty, trial == nil else { return }
        darkPaper = prefersDarkPaper
        pagePixels = nil
        needsDisplay = true
    }
    var pairs: [(String,String)] {
        let notes = route.direction.notes
        return Array(zip(notes.0.lines,notes.1.lines))
    }
    var lines: [TextLine] {
        pairs.enumerated().map { index, pair in
            let size = (pair.0 as NSString).size(withAttributes: [.font: font(index)])
            return TextLine(text: pair.0, rect: CGRect(origin: CGPoint(x: 28, y: CGFloat(43+index*59)), size: size))
        }
    }
    func font(_ i: Int) -> NSFont {
        let base: NSFont
        if i == 0, route.direction.source.code == "en" {
            base = NSFont(name:"Georgia",size:28) ?? .systemFont(ofSize:28,weight:.semibold)
        } else {
            base = i == 0 ? .systemFont(ofSize:26,weight:.semibold) : .systemFont(ofSize:16)
        }
        let width = (pairs[i].0 as NSString).size(withAttributes:[.font:base]).width
        return width > 438 ? NSFontManager.shared.convert(base,toSize:floor(base.pointSize*438/width)) : base
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.inVisibleRect,.mouseMoved,.mouseEnteredAndExited,.activeInKeyWindow],
                                  owner:self,userInfo:nil)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseMoved(with event:NSEvent) {
        guard !peek, !review.visible, let result = readingResult else { original.hide(); return }
        let point = convert(event.locationInWindow,from:nil)
        original.show(OriginalPreview.hit(at:point,paints:hits,reading:result.reading),at:point,in:self)
    }
    override func mouseExited(with event:NSEvent) { original.hide() }
    var readingResult: Typesetter? {
        if let liveResult { return liveResult }
        guard !chosen.isEmpty else { return nil }
        let entries = example.entries(direction:route.direction)
        let all = example == .sky ? lines.map { Paragraph(lines:[$0]) } : entries.map(\.paragraph)
        var protected = all.indices.filter { !chosen.contains($0) }.map { all[$0].rect }
        if example == .sky { protected.append(CGRect(x:bounds.width-282,y:0,width:282,height:bounds.height)) }
        if pagePixels == nil && (example != .sky || darkPaper) {
            pagePixels = Pixels(sampleImage(),size:Example.size)
        }
        let page = Reading(direction:route.direction,size:Example.size,segments:chosen.map { all[$0] },otherText:protected,pixels:pagePixels)
        let translations = Dictionary(uniqueKeysWithValues:chosen.enumerated().map { id,index in
            (id, example == .sky ? pairs[index].1 : entries[index].translation)
        })
        return Typesetter(reading:page,translations:translations)
    }
    func copyReading(_ kind:CopyKind) {
        guard let result = readingResult, result.copy(kind) else { return }
        let report = ReadingReport(result,paints:hits)
        let limited = kind == .target && report.translated < report.total
        onStatus?(limited ? "已复制 \(report.translated)/\(report.total) 段译文" : "已复制"+kind.rawValue)
    }
    func openReview() {
        guard finished, let result = liveResult else { return }
        original.hide()
        review.route = { [weak self] in self?.route }
        review.onUpdate = { [weak self] next in
            self?.liveResult = next
            self?.timing = ""
            self?.updateReport()
        }
        review.open(in:self,result:result,paints:hits)
    }
    private func updateReport() {
        guard finished, let result = liveResult else { return }
        hits = pageLayout.update(result,mode:mode)
        let report = ReadingReport(result,paints:hits)
        let name = route.engine == .apple ? "本机实译" : route.engine.rawValue
        onReport?(report)
        onStatus?(name+" · "+report.summary+(report.issues.isEmpty ? timing : ""))
        review.refresh(result,paints:hits)
        needsDisplay = true
    }
    func resetReading() {
        original.hide()
        review.close()
        finished = false
        timing = ""
        hits = []
        trial?.cancel()
        trial = nil; liveResult = nil; pageLayout = PageLayout()
        if !chosen.isEmpty { chosen = [] }
        updatePaper()
        needsDisplay = true
    }
    private func drawPage() {
        if example == .sky { drawSky() } else { example.draw(direction:route.direction,dark:darkPaper) }
    }
    func sampleImage() -> CGImage {
        Example.rasterize { drawPage() }
    }
    private func translateSample(_ selection:CGRect) {
        let started = ProcessInfo.processInfo.systemUptime
        let route = self.route, previewAvailable = self.previewAvailable
        let source = sampleImage()
        onChange?(true)
        onStatus?("正在识别文字…")
        trial = Task { [weak self] in
            do {
                let page = try await OCR.readInteractive(source,size:Example.size,direction:route.direction)
                try Task.checkCancellation()
                guard let self else { return }
                // Read the complete sample so a partial drag can select a whole
                // paragraph. Unselected words remain obstacles for the layout.
                var chosen: [Paragraph] = []
                var protected = page.otherText
                for p in page.segments {
                    if p.lines.contains(where:{ $0.rect.intersects(selection) }) {
                        chosen.append(p)
                    } else { protected.append(p.rect) }
                }
                guard !chosen.isEmpty else { throw ReaderError.noText }
                let input = Reading(direction:route.direction,size:page.size,segments:chosen,otherText:protected,pixels:page.pixels)
                self.onStatus?("正在翻译…")
                var firstMS: Int?
                let progress = TranslationProgress()
                var failure:Error?
                do {
                    _ = try await Translator.run(input,route:route,previewAvailable:previewAvailable,
                                                 progress:progress,onProgress:{ _ in
                        guard !Task.isCancelled else { return }
                        if firstMS == nil {
                            firstMS = Int((ProcessInfo.processInfo.systemUptime-started)*1000)
                            if !progress.draftIDs.isEmpty {
                                self.onStatus?("已显示初译，等待\(route.engine.rawValue) 完成…")
                            }
                        }
                        self.liveResult = progress.result(input,route:route)
                        self.needsDisplay = true
                    })
                } catch { failure = error }
                try Task.checkCancellation()
                let result = progress.result(input,route:route,error:failure)
                self.liveResult = result
                _ = self.pageLayout.update(result,mode:self.mode)
                let total = Int((ProcessInfo.processInfo.systemUptime-started)*1000)
                self.timing = firstMS.map { " · 首批 \($0) ms · 完成 \(total) ms" } ?? ""
                self.finished = true
                self.updateReport()
            } catch {
                guard !Task.isCancelled else { return }
                self?.onStatus?(Translator.message(error))
            }
        }
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        peek = false; resetReading(); onChange?(false)
        start = convert(event.locationInWindow, from: nil); rect = .zero; needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        rect = selectionRect(start,convert(event.locationInWindow,from:nil),in:bounds)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        start = nil
        if livePractice, !rect.isEmpty {
            let selection = rect
            rect = .zero; needsDisplay = true
            translateSample(selection)
            return
        }
        let blocks = example == .sky ? lines.map { Paragraph(lines:[$0]) } : example.entries(direction:route.direction).map(\.paragraph)
        let hits = blocks.indices.filter { index in blocks[index].lines.contains { $0.rect.intersects(rect) } }
        chosen = IndexSet(hits); onChange?(!hits.isEmpty)
        rect = .zero
        needsDisplay = true
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 2: if !event.isARepeat { openReview() }
        case 35: if !event.isARepeat { onPin?() }
        case 48: if !event.isARepeat { onToggle?() }
        case 49: peek = true
        case 53: start = nil; resetReading(); rect = .zero; onChange?(false)
        default: super.keyDown(with:event)
        }
    }
    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { peek = false } else { super.keyUp(with:event) }
    }
    override func resignFirstResponder() -> Bool {
        original.hide()
        peek = false
        return super.resignFirstResponder()
    }
    @objc func copy(_ sender:Any?) { copyReading(.target) }
    override func draw(_ dirtyRect: NSRect) {
        drawPage()
        if let output = readingResult, !peek {
            hits = pageLayout.update(output,mode:mode)
            for paint in hits { paint.draw() }
        }
        if start != nil && !rect.isEmpty {
            CaptureFrame.draw(rect,onDark:darkPaper || example == .settings)
        } else if example == .sky, start == nil, chosen.isEmpty, trial == nil, !peek {
            // A hint in the view only, never in the OCR or pinned image.
            CaptureFrame.draw(lines[1].rect.insetBy(dx:-8,dy:-6),onDark:darkPaper,hint:true)
        }
    }
    private func drawSky() {
        NSColor(hex:darkPaper ? 0x24272A : 0xFFFFFF).setFill(); bounds.fill()
        let sky = CGRect(x:bounds.width-276,y:20,width:256,height:bounds.height-40)
        Landscape.draw(in:sky)
        let header = NSAttributedString(string:route.direction.notes.0.header+"  /  04",attributes:[
            .font:NSFont.monospacedDigitSystemFont(ofSize:12,weight:.medium),
            .foregroundColor:NSColor(hex:darkPaper ? 0xA2ADB0 : 0x626C70)])
        header.draw(at: CGPoint(x:28,y:20))
        let source = lines
        for (i,line) in source.enumerated() {
            (line.text as NSString).draw(at: line.rect.origin,withAttributes:[
                .font:font(i),.foregroundColor:NSColor(hex:darkPaper ? 0xF0F3F3 : 0x1B2426)])
        }
    }
}

struct PracticeSheet: NSViewRepresentable {
    @ObservedObject var app: AppModel
    func makeNSView(context:Context) -> PracticeView {
        let v = PracticeView()
        app.practiceView = v
        v.onPin = { [weak app] in app?.pinPractice?() }
        v.onToggle = { [weak app] in app?.flip() }
        v.onChange = { [weak app] b in app?.practicing = b }
        v.onReport = { [weak app] report in app?.practiceReport = report }
        v.onStatus = { [weak app] s in app?.practiceStatus = s }
        return v
    }
    func updateNSView(_ v: PracticeView,context:Context) {
        v.example = app.example
        v.prefersDarkPaper = context.environment.colorScheme == .dark
        v.livePractice = app.livePractice
        v.route = app.route
        v.previewAvailable = app.languagesReady
        v.mode = app.mode
        if !app.practicing { v.resetReading() }
    }
}
