import AppKit
import Translation

@main struct Performance {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do { try await run(); exit(0) }
            catch { print(error); exit(1) }
        }
        app.run()
    }
    static func now() -> Double { ProcessInfo.processInfo.systemUptime * 1000 }
    @MainActor static func run() async throws {
        guard #available(macOS 26.4,*) else { return }
        for strategy in [TranslationSession.Strategy.lowLatency,.highFidelity] {
            let status = await LanguageAvailability(preferredStrategy:strategy).status(from: TextLanguage.english.locale,to:TextLanguage.chinese.locale)
            print(strategy == .lowLatency ? "standard" : "quality",status)
        }
        let practice = PracticeView(frame:CGRect(origin:.zero,size:Example.size))
        practice.route = .apple(.enZh)
        for example in [Example.settings,Example.web,Example.sky] {
            practice.example = example
            let image = practice.sampleImage()
            try NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/\(example.rawValue).png"))
            var firstTimes = [Double](), totalTimes = [Double]()
            for i in 0...5 {
                let start = now()
                let reading = try await OCR.read(image,size:Example.size,direction:.enZh)
                let recognized = now()
                let session = TranslationSession(installedSource:TextLanguage.english.locale,target:TextLanguage.chinese.locale)
                var first = 0.0
                var page = PageLayout()
                let result = try await Translator.run(reading,route:.apple(.enZh),apple:session,onProgress:{ values in
                    if !values.isEmpty && first == 0 {
                        first = now()
                        _ = page.update(Typesetter(reading:reading,translations:values),mode:.bilingual)
                    }
                })
                let translated = now()
                let plans = page.update(Typesetter(reading:reading,translations:result),mode:.bilingual)
                let end = now()
                if i > 0 {
                    firstTimes.append(first-start)
                    totalTimes.append(end-start)
                }
                print(example.rawValue,i,"OCR/first/translation/layout/total", [recognized-start,first-start,translated-recognized,end-translated,end-start].map { Int($0.rounded()) },"segments:",reading.segments.count,"drawn:",plans.count,"bi:",plans.filter{$0.mask == nil || $0.runs.count==2}.count)
                if i == 1 {
                    for (k,p) in reading.segments.enumerated() {print(p.lines.count,p.rect,p.text,"=>",result[k] ?? "-") }
                    let rep = NSBitmapImageRep(cgImage:image)
                    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1536,pixelsHigh:568,bitsPerSample:8,
                        samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
                    NSGraphicsContext.saveGraphicsState()
                    let cg = NSGraphicsContext(bitmapImageRep:bitmap)!.cgContext
                    cg.draw(rep.cgImage!,in:CGRect(x:0,y:0,width:1536,height:568))
                    cg.translateBy(x:0,y:568)
                    cg.scaleBy(x:2,y:-2)
                    NSGraphicsContext.current = NSGraphicsContext(cgContext:cg,flipped:true)
                    for p in plans { p.draw() }
                    NSGraphicsContext.restoreGraphicsState()
                    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/\(example.rawValue)-新版.png"))
                }
            }
            print(example.rawValue,"warm median first/total ms",Int(firstTimes.sorted()[2].rounded()),Int(totalTimes.sorted()[2].rounded()))
        }
    }
}
