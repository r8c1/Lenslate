import AppKit
import SwiftUI
import Translation

extension Checks {
    @MainActor static func reliabilityChecks() async throws {
        func block(_ s:String, _ x:Int, _ y:Int, _ w:Int = 245) -> Paragraph {
            Paragraph(lines:[TextLine(text:s,rect:CGRect(x:x,y:y,width:w,height:18))])
        }
        let title = block("A guide to managing your offline reading list",20,10,600)
        let columns = [block("First, choose an article.",20,60), block("Switch to airplane mode.",404,72),
                       block("Then save it.",20,130), block("Finally, open the article.",404,142)]
        let page = Reading(direction:.enZh,size:Example.size, segments:[title]+columns, otherText:[], pixels:nil)
        let mixed = block("Open https://example.com to continue.",20,30)
        assert(ProtectedText.classify(mixed.lines[0].text,source:.english) == .prose)
        assert(page.columns == [[0],[1,3],[2,4]])
        let fake = try TranslationRoute.configured(.deepL,direction:.enZh,key:"test")
        let order = [0,1,3,2,4]
        let labels = page.segments.map(\.text)
        var batches = [[String]]()
        let values = try await Translator.run(page,route:fake,transport:{ request in
            let body = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            let texts = body["text"] as! [String]
            assert(body["context"] as? String == texts.joined(separator:"\n"))
            batches.append(texts)
            return try deepReply(texts.map { "译文 \(labels.firstIndex(of:$0)!)" })
        })
        assert(batches == [[labels[0]],[labels[1],labels[3]],[labels[2],labels[4]]])
        let typed = Typesetter(reading:page,translations:values)
        assert(typed.text(for:.source) == order.map { labels[$0] }.joined(separator:"\n\n"))
        assert(typed.text(for:.target) == order.map { "译文 \($0)" }.joined(separator:"\n\n"))
        assert(typed.text(for:.both) == order.map { labels[$0]+"\n译文 \($0)" }.joined(separator:"\n\n"))
        for item in typed.plan(.replace) {
            assert(item.bounds.intersects(page.segments[item.segmentID].rect))
            assert(item.runs.last?.value.string == values[item.segmentID])
        }
        let caption = block("Figure 1. Another set of instructions",25,180,635)
        let bottom = columns.map { block($0.text,Int($0.rect.minX),Int($0.rect.minY)+200) }
        let split = Reading(direction:.enZh,size:CGSize(width:768,height:400),segments:columns+[caption]+bottom,otherText:[],pixels:nil)
        assert(split.columns == [[0,2],[1,3],[4],[5,7],[6,8]])
        let table = [block("Name",5,10),block("Status",400,10),block("Alpha",5,40),
                     block("Active",400,40),block("Beta",5,70),block("Disabled",400,70)]
        assert(Reading(direction:.enZh,size:Example.size,segments:table,otherText:[],pixels:nil).columns == [[0,1,2,3,4,5]])
        let smallTable = Reading(direction:.enZh,size:Example.size,segments:[
            block("Storage",5,10),block("Document",5,65),block("Minimum space",400,63),
            block("Local archive",5,100),block("250 MB required",400,99)],otherText:[],pixels:nil)
        assert(smallTable.columns == [[0,1,2,3,4]])
        assert(TranslationPlan(smallTable).direct[1] == "文档")
        let alignedProse = Reading(direction:.enZh,size:Example.size,segments:[
            block("Open the book.",5,25),block("Save a copy.",400,25),
            block("Turn the page.",5,70),block("Close the book.",400,70)],otherText:[],pixels:nil)
        assert(alignedProse.columns == [[0,2],[1,3]])
        try await protectedChecks(route:fake)
        let tiny = Reading(direction:.enZh,size:CGSize(width:300,height:110),
            segments:[block("Save",10,14,40),block("Retry",260,90,36)],otherText:[],pixels:nil)
        let full = Typesetter(reading:tiny,translations:[0:"保存",1:"重新尝试刚才失败的操作"])
        assert(full.plan(.bilingual).map(\.segmentID) == [0])
        assert(full.text(for:.target) == "保存\n\n重新尝试刚才失败的操作")
        let hidden = ReadingReport(full,paints:full.plan(.bilingual))
        assert(hidden.total == 2 && hidden.translated == 2 && hidden.shown == 1)
        assert(hidden.issues.count == 1 && hidden.issues[0].hidden && !hidden.issues[0].needsRetry)
        let known = TranslationProgress([0:"保存"])
        var missing = known.result(tiny,route:fake,error:EngineError.timeout)
        let unavailable = ReadingReport(missing,paints:missing.plan(.bilingual))
        assert(unavailable.summary == "已译 1/2 段" && unavailable.issues.first?.needsRetry == true)
        assert(missing.text(for:.target) == "保存" && missing.text(for:.both).hasSuffix("Retry"))
        known.draft = [1:"初译"]
        missing = known.result(tiny,route:fake,error:EngineError.timeout)
        let preview = ReadingReport(missing,paints:missing.plan(.replace))
        assert(preview.drafts == 1 && preview.issues.first?.draft == true)
        let restored = try await missing.retry(1,route:fake,transport:{ _ in fatalError("Local label") })
        assert(restored.translations == [0:"保存",1:"重试"] && restored.draftIDs.isEmpty && restored.failures.isEmpty)
        try testResultViews(missing,full,restored)
        print("Reading checks passed: protected text, spanning headings, captions, table, draft, partial results and retry")
    }

    private static func deepReply(_ values:[String]) throws -> (Data,Int) {
        (try JSONSerialization.data(withJSONObject:["translations":values.map { ["text":$0] }]),200)
    }

    @MainActor private static func protectedChecks(route:TranslationRoute) async throws {
        func reading(_ lines:[String]) -> Reading {
            let segments = lines.enumerated().map { i,s in
                Paragraph(lines:[TextLine(text:s,rect:CGRect(x:10,y:i*50,width:600,height:20))])
            }
            return Reading(direction:.enZh,size:CGSize(width:700,height:lines.count*50),segments:segments,otherText:[],pixels:nil)
        }
        let url = "https://private.example/path?q=secret&n=5"
        let lines = ["Open \(url) to continue.",url,"Use --no-cache for 20 MB.",
                     "Do not delete ~/private/config.json.", "curl -o report \(url)", "Save"]
        let source = reading(lines)
        assert(source.verbatim == [1,4])
        let plan = TranslationPlan(source)
        assert(plan.pending == ["Open ZXQ1001XZ to continue.","Use ZXQ1002XZ for 20 MB.","Do not delete ZXQ1003XZ."])
        let translated = try await Translator.run(source,route:route,transport:{ request in
            let body = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            assert(body["text"] as? [String] == plan.pending && body["context"] as? String == plan.pending.joined(separator:"\n"))
            return try deepReply(["打开 ZXQ1001XZ 以继续。","使用 ZXQ1002XZ 处理 20 MB。","不要删除 ZXQ1003XZ。"])
        })
        let copy = Typesetter(reading:source,translations:translated)
        assert(copy.text(for:.source) == lines.joined(separator:"\n\n"))
        assert(copy.text(for:.target) == "打开 \(url) 以继续。\n\n使用 --no-cache 处理 20 MB。\n\n不要删除 ~/private/config.json。\n\n保存")
        assert(copy.text(for:.both).contains(lines[4]))
        let lone = try await Translator.run(reading([url,"/var/tmp/private","--no-cache"]),route:route,
                                           transport:{ _ in fatalError("Standalone literal left device") })
        assert(lone.isEmpty)
        let sample = "Put \"~/Library/Application Support\" in C:\\Temp\\test.ini and use --output=private.json."
        for s in ["Let users choose a new path.", "Import photos from ~/private.", "Git is installed."] {
            assert(ProtectedText.classify(s,source:.english) == .prose)
        }
        for s in ["let user = value", "import Foundation", "export TOKEN=test", "git add path"] {
            assert(ProtectedText.classify(s,source:.english) == .verbatim)
        }
        let spaced = "Use --token secret987 and --config config.json with --no-cache if needed."
        let args = ProtectedText(spaced)
        assert(args.masked == "Use ZXQ1001XZ and ZXQ1002XZ with ZXQ1003XZ if needed.")
        assert(args.restored(args.masked) == spaced)
        assert(args.restored("ZXQ1002XZ ZXQ1001XZ ZXQ1003XZ") == nil)
        let literal = ProtectedText(sample)
        assert(literal.count == 3 && literal.restored(literal.masked) == sample)
        for bad in ["打开链接。","ZXQ1001XZ ZXQ1001XZ","ZXQ8888XZ"] {
            assert(plan.restore(bad,at:0) == nil)
        }
        let progress = TranslationProgress()
        progress.draft[0] = "临时初译"
        do {
            _ = try await Translator.run(source,route:route,transport:{ _ in
                try deepReply(["链接不见了。","使用 ZXQ1002XZ 处理 20 MB。","不要删除 ZXQ1003XZ。"])
            },progress:progress)
            assertionFailure("Missing placeholder accepted")
        } catch ReaderError.alteredLiteral {}
        let partial = progress.result(source,route:route,error:ReaderError.alteredLiteral)
        assert(partial.translations[0] == nil && partial.failures.keys.sorted() == [0])
        assert(!partial.draftIDs.contains(0) && !partial.text(for:.target).contains("初译"))
        var interrupted = Typesetter(reading:source,translations:[0:"初译",5:"保存"],draftIDs:[0])
        interrupted.markUnfinished("超时")
        assert(interrupted.failures.keys.sorted() == [0,2,3] && interrupted.translations[5] == "保存")
        assert(partial.text(for:.both).hasPrefix(lines[0]) && partial.translations[3] == translated[3])
        let same = try await partial.retry(0,route:.apple(.enZh),transport:{ _ in fatalError("Route changed") })
        assert(same.translations == partial.translations)
        let complete = try await partial.retry(0,route:route,transport:{ request in
            let body = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            assert(body["text"] as? [String] == [plan.pending[0]])
            assert(body["context"] as? String == plan.pending[0])
            return try deepReply(["打开 ZXQ1001XZ 以继续。"])
        })
        assert(complete.translations == translated && complete.failures.isEmpty)
        _ = try await complete.retry(0,route:route,transport:{ _ in fatalError("Already translated") })

        // The next batch may use a previous translation as context. It must
        // never use the version in which private values have been restored.
        let multi = reading((0..<11).map { "More details about group \($0)." } + [lines[0],lines[3]])
        let chat = try TranslationRoute.configured(.chat,direction:.enZh,endpoint:"https://test.example/chat",model:"test",key:"test")
        let local = try TranslationRoute.configured(.ollama,direction:.enZh,model:"test")
        for engine in [chat,local] {
            var calls = 0
            let map = try await Translator.run(multi,route:engine,transport:{ req in
                calls += 1
                let raw = String(decoding:req.httpBody!,as:UTF8.self)
                for value in ["secret","private","config.json"] { assert(!raw.contains(value)) }
                let body = try JSONSerialization.jsonObject(with:req.httpBody!) as! [String:Any]
                let messages = body["messages"] as! [[String:String]]
                let input = try JSONSerialization.jsonObject(with:Data(messages[1]["content"]!.utf8)) as! [String:Any]
                let items = input["items"] as! [[String:Any]]
                if calls == 2 { assert((input["context"] as! String).contains("ZXQ1001XZ")) }
                let content = try JSONSerialization.data(withJSONObject:["translations":items])
                let envelope = ["message":["content":String(decoding:content,as:UTF8.self)]]
                if engine.engine == .ollama { return (try JSONSerialization.data(withJSONObject:envelope),200) }
                return (try JSONSerialization.data(withJSONObject:["choices":[envelope]]),200)
            })
            assert(calls == 2 && map[11] == lines[0] && map[12] == lines[3])
        }
    }

    @MainActor private static func testResultViews(_ draft:Typesetter,_ full:Typesetter,_ complete:Typesetter) throws {
        let area = SelectionView(frame:CGRect(x:0,y:0,width:1440,height:900))
        area.selection = area.bounds
        area.choosing = false
        let icon = CGRect(x:1378,y:10,width:32,height:32)
        let withIcon = Reading(direction:.enZh,size:area.bounds.size,segments:full.reading.segments,otherText:[icon],pixels:nil)
        area.result = Typesetter(reading:withIcon,translations:full.translations)
        area.paints = full.plan(.bilingual)
        area.installBar()
        assert(area.bar!.hasDetails && area.bar!.isHidden && area.handle != nil)
        assert(!area.handle!.frame.intersects(icon))
        area.handle?.toggle?()
        assert(!area.bar!.isHidden)
        area.selection = CGRect(x:5,y:0,width:700,height:900)
        area.installBar()
        assert(area.handle == nil && !area.bar!.frame.intersects(area.selection))
        if let screen = NSScreen.main {
            let blank = NSImage(size:draft.reading.size,flipped:false) { rect in
                NSColor.white.setFill()
                rect.fill()
                return true
            }
            let panel = PinnedPanel(result:draft,image:blank,
                                    target:area.selection,screen:screen,mode:.bilingual)
            let view = panel.resultView
            assert(view.bar!.hasDetails && !view.bar!.frame.intersects(view.selection))
            _ = try image(view,named:"review-pin")
            let details = ReviewContent(report:ReadingReport(draft,paints:view.paints),busy:nil,
                                        routeName:"DeepL",retry:{ _ in },close:{})
            let host = NSHostingView(rootView:details)
            host.sizingOptions = []
            let frame = CGRect(x:0,y:0,width:480,height:368)
            let container = NSWindow(contentRect:frame,styleMask:.borderless,backing:.buffered,defer:false)
            container.contentView = host
            _ = try image(host,named:"review-details")
            view.review.onUpdate?(complete)
            assert(view.result?.draftIDs.isEmpty == true && !view.bar!.hasDetails)
            assert(view.selection.minY == 46 && !view.bar!.frame.intersects(view.selection))
        }
    }
    @available(macOS 26,*)
    @MainActor static func visionReliability() async throws {
        for page in 0...1 {
            let sheet = Example.rasterize {
                NSColor.white.setFill()
                CGRect(origin:.zero,size:Example.size).fill()
                func line(_ value:String,_ x:Int,_ y:Int,_ size:CGFloat = 16) {
                    let font = NSFont.systemFont(ofSize:size,weight:size > 18 ? .bold : .regular)
                    (value as NSString).draw(at:CGPoint(x:x,y:y),withAttributes:[.font:font,.foregroundColor:NSColor(hex:0x152F3B)])
                }
                if page == 0 {
                    line("A practical guide to managing your offline reading list",25,16,23)
                    line("First, choose an article to read.",25,78)
                    line("Then save it to your reading list.",25,168)
                    line("Switch your device to airplane mode.",404,91)
                    line("Finally, open the saved article.",404,181)
                } else {
                    line("Setting up your local workspace",25,16,23)
                    line("Open https://example.com to continue.",25,72)
                    line("Use --no-cache if the download fails.",25,125)
                    line("Do not delete your local copy.",25,178)
                }
            }
            let reading = try await OCR.read(sheet,size:Example.size,direction:.enZh)
            let values = try await Translator.run(reading,route:.apple(.enZh),apple:TranslationDirection.enZh.session(fluent:false))
            let result = Typesetter(reading:reading,translations:values)
            let original = result.text(for:.source)
            let translation = result.text(for:.target)
            if page == 0 {
                assert(reading.columns.map(\.count) == [1,2,2])
                assert(original.range(of:"Then save")!.lowerBound < original.range(of:"Switch your")!.lowerBound)
            } else {
                assert(original.contains("Open https://example.com to continue."))
                assert(translation.contains("https://example.com") && translation.contains("--no-cache"))
                assert(!translation.contains("ZXQ"))
            }
            assert(values.count == reading.segments.count)
            let overlay = SelectionView(frame:reading.bounds)
            overlay.choosing = false
            overlay.selection = reading.bounds
            overlay.paints = result.plan(.bilingual)
            let window = NSWindow(contentRect:reading.bounds,styleMask:.borderless,backing:.buffered,defer:false)
            window.contentView = overlay
            let layer = try image(overlay,named:"regression-layer")
            try composite(page:sheet,layer:layer,name:page == 0 ? "regression-order" : "regression-url")
            print("Vision + Apple:",page,"sections",reading.columns.map(\.count),"translated",values.count)
        }
    }
}
