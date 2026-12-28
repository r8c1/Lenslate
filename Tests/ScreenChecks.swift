import AppKit
import ScreenCaptureKit
import Translation
import QuartzCore

@main @MainActor struct ScreenChecks {
    static let folder = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/screens-0.5.1")
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                guard #available(macOS 26,*),
                      await LanguageAvailability().status(from:TextLanguage.english.locale,to:TextLanguage.chinese.locale) == .installed
                else { print("Install the offline English and Simplified Chinese language pair."); exit(1) }
                if CommandLine.arguments.contains("--latency") {
                    try await CaptureChecks.run()
                } else {
                    try await run(acceptance:CommandLine.arguments.contains("--acceptance"))
                }
                exit(0)
            } catch { print("Screen tests failed:",error); exit(1) }
        }
        app.run()
    }

    static func save(_ image:CGImage,_ name:String) throws {
        let bytes = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!
        try bytes.write(to:folder.appendingPathComponent(name+".png"))
    }

    static func composite(_ image:CGImage, paints:[Paint]) -> CGImage {
        let ctx = CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:0,
                            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height))
        ctx.translateBy(x:0,y:CGFloat(image.height))
        ctx.scaleBy(x:CGFloat(image.width)/ScreenFixtures.size.width,y: -CGFloat(image.height)/ScreenFixtures.size.height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:ctx,flipped:true)
        for paint in paints { paint.draw() }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }

    static func inspect(_ c:ScreenCase, image:CGImage) async throws -> (String,String) {
        try save(image,c.name)
        let reading = try await OCR.read(image,size:ScreenFixtures.size,direction:.enZh)
        let values = try await Translator.run(reading,route:.apple(.enZh))
        let result = Typesetter(reading:reading,translations:values)
        let both = result.plan(.bilingual), single = result.plan(.replace)
        try save(composite(image,paints:both),c.name+"-both")
        try save(composite(image,paints:single),c.name+"-replace")
        let order = reading.columns.flatMap { $0 }
        var last = -1, ids = Set<Int>(), issues = [String]()
        let expected = [c.title]+c.lines+[c.caption].compactMap { $0 }
        if result.text(for:.source) != expected.joined(separator:"\n\n") {
            issues.append("复制原文或顺序不符")
        }
        for id in order where !reading.verbatim.contains(id) {
            guard let text = values[id], result.text(for:.both).contains(reading.segments[id].text+"\n"+text) else {
                issues.append("双语复制缺段"); continue
            }
            ids.insert(id)
            for layout in [both,single] {
                if let paint = layout.first(where:{ $0.segmentID == id }), paint.runs.last?.value.string != text {
                    issues.append("绘制内容与复制不符")
                }
            }
        }
        if c.lines.contains(where:{ $0.hasPrefix("npm ") }) &&
            !result.text(for:.both).contains("npm install --no-cache") { issues.append("命令缺失") }
        let pairs = order.map { "\(reading.segments[$0].text) → \(values[$0] ?? "—")" }
        var checks = c.checks
        if c.caption != nil { checks.append(("Figure 1",["绿","电池","充满/充足/充好/充饱/充电/满电"])) }
        for (needle,terms) in checks {
            let exact = order.firstIndex { reading.segments[$0].text.caseInsensitiveCompare(needle) == .orderedSame }
            guard let pos = exact ?? order.firstIndex(where:{ reading.segments[$0].text.localizedCaseInsensitiveContains(needle) }) else {
                issues.append("漏识别 "+needle); continue
            }
            if pos < last { issues.append("错序 "+needle) }
            last = pos
            let id = order[pos]
            ids.insert(id)
            guard let translated = values[id] else { issues.append("未译 "+needle); continue }
            for term in terms where !term.components(separatedBy:"/").contains(where:{ translated.contains($0) }) {
                issues.append("译意待核 "+term)
            }
        }
        // A selection covering the entire window must leave the compact
        // toolbar handle clear of both text and marked switches.
        let layer = SelectionView(frame:ScreenFixtures.rect)
        layer.choosing = false
        layer.selection = layer.bounds
        layer.result = result
        layer.paints = both
        layer.installBar()
        guard let handle = layer.handle?.frame, layer.bar?.isHidden == true else { throw ReaderError.noSpace }
        if reading.segments.contains(where:{ $0.rect.intersects(handle) }) ||
            both.contains(where:{ $0.bounds.intersects(handle) }) { issues.append("工具栏遮字") }
        if c.family == .ui {
            for i in 0..<4 {
                let button = ScreenFixtures.control(i)
                if handle.intersects(button) || (both+single).contains(where:{ paint in
                    paint.repairs.contains { $0.rect.intersects(button) } ||
                        paint.runs.contains { $0.box.intersects(button) }
                }) { issues.append("控件相交 \(i+1)") }
            }
        }
        let shown = Set(both.map(\.segmentID))
        let bilingual = Set(both.filter { $0.mask == nil || $0.runs.count == 2 }.map(\.segmentID))
        let details = Set(ReadingReport(result,paints:both).issues.filter { $0.hidden }.map(\.id))
        if !ids.isSubset(of:shown.union(details)) { issues.append("放不下且无详情") }
        let state = ids.isSubset(of:bilingual) ? "双语" : ids.isSubset(of:shown) ? "仅译文" : "详情可读"
        let status = issues.isEmpty ? state : issues.joined(separator:"，")
        return (status,pairs.joined(separator:" / "))
    }

    static func run(acceptance:Bool) async throws {
        let samples = ScreenCase.samples(acceptance:acceptance)
        let name = acceptance ? "acceptance" : "development"
        var output = "样本\t标题\t结果\t原文和译文\n"
        var totals = [String:Int]()
        for c in samples {
            do {
                let image = c.family == .web ? try await ScreenFixtures.web(c,folder:folder) :
                    try ScreenFixtures.native(c,folder:folder)
                let (status,pairs) = try await inspect(c,image:image)
                totals[status,default:0] += 1
                output += "\(c.name)\t\(c.title)\t\(status)\t\(pairs)\n"
                print(c.name,status)
            } catch {
                output += "\(c.name)\t\(c.title)\t失败\t\(error.localizedDescription)\n"
                print(c.name,"failed",error)
            }
            try output.write(to:folder.appendingPathComponent(name+".tsv"),atomically:true,encoding:.utf8)
        }
        let passed = ["双语","仅译文","详情可读"].reduce(0) { $0+(totals[$1] ?? 0) }
        print(name,passed,"/",samples.count,totals)
        if passed != samples.count { throw ReaderError.translation }
    }
}
