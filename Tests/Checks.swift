import AppKit
import SwiftUI
import Translation

@main struct Checks {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do { try await run(); print("Checks passed."); exit(0) }
            catch { print("Checks failed:", error); exit(1) }
        }
        app.run()
    }

    @MainActor static func image(_ view:NSView, named name:String) throws -> CGImage {
        view.layoutSubtreeIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:rep)
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/\(name).png"))
        return rep.cgImage!
    }

    // Simulate window compositing in memory. Only the generated test article is used.
    @MainActor static func composite(page:CGImage, layer:CGImage, name:String) throws {
        let rect = CGRect(x:0,y:0,width:page.width,height:page.height)
        let context = CGContext(data:nil,width:page.width,height:page.height,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(page,in:rect)
        context.draw(layer,in:rect)
        let out = NSBitmapImageRep(cgImage:context.makeImage()!)
        try out.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/\(name).png"))
    }

    @MainActor static func run() async throws {
        try await languageChecks()
        try await selectionChecks()
        try await reliabilityChecks()
        try checkBrand()
        try await inputChecks()
        try await engineChecks()
        try await interactionChecks()
        let page = CGRect(x:0,y:0,width:768,height:284)
        assert(selectionRect(CGPoint(x:300,y:200), CGPoint(x:-30,y:50), in:page) == CGRect(x:0,y:50,width:300,height:150))
        let sample = PracticeView(frame:page)
        sample.route = .apple(.enZh)
        let window = NSWindow(contentRect:page,styleMask:.borderless,backing:.buffered,defer:false)
        window.contentView = sample
        _ = try image(sample,named:"practice")
        // OCR and pinned results use the unmarked document, without the
        // view's drag hint. Exercise the same path as a live practice session.
        let original = sample.sampleImage()
        func mouse(_ type: NSEvent.EventType, x:Int,y:Int) -> NSEvent {
            NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:284-y),modifierFlags:[],timestamp:0,
                               windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        sample.mouseDown(with: mouse(.leftMouseDown,x:6,y:91))
        sample.mouseDragged(with: mouse(.leftMouseDragged,x:463,y:251))
        sample.mouseUp(with: mouse(.leftMouseUp,x:463,y:251))
        assert(sample.chosen == IndexSet(integersIn:1...3))
        _ = try image(sample,named:"both")
        func key(_ code:UInt16, _ type:NSEvent.EventType = .keyDown) -> NSEvent {
            NSEvent.keyEvent(with:type, location:.zero, modifierFlags:[], timestamp:0, windowNumber:window.windowNumber,
                             context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code)!
        }
        sample.onToggle = { [weak sample] in sample?.mode = .replace }
        sample.keyDown(with:key(48))
        assert(sample.mode == .replace)
        _ = try image(sample,named:"only")
        sample.keyDown(with:key(49))
        assert(sample.peek)
        sample.keyUp(with:key(49,.keyUp))
        assert(!sample.peek)
        sample.keyDown(with:key(53))
        assert(sample.chosen.isEmpty)
        try await checkHome()
        let blocks = sample.lines.map { Paragraph(lines: [$0]) }
        let translations = Dictionary(uniqueKeysWithValues:sample.pairs.enumerated().map { ($0.offset,$0.element.1) })
        let reading = Reading(direction:.enZh,size:page.size,segments:blocks,otherText:[],pixels:Pixels(original,size:page.size))
        let layout = Typesetter(reading:reading,translations:translations)
        assert(layout.plan(.bilingual).count == 4)
        assert(layout.plan(.replace).count == 4)
        assert(layout.plan(.bilingual).allSatisfy { $0.mask == nil })
        assert(layout.plan(.replace).allSatisfy { $0.mask != nil })
        let tiny = Reading(direction:.enZh,size:CGSize(width:36,height:18),segments:[Paragraph(lines:[
            TextLine(text:"Edit",rect:CGRect(x:0,y:0,width:36,height:18))])],otherText:[],pixels:nil)
        let switcher = Typesetter(reading:tiny,translations:[0:"编辑"])
        assert(switcher.plan(.bilingual).first?.mask != nil)
        assert(Typesetter(reading:tiny,translations:[0:"这段文字不可能放得下"]).plan(.replace).isEmpty)
        let darkRep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:768,pixelsHigh:284,bitsPerSample:8,
                        samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:darkRep)
        NSColor.black.setFill(); page.fill()
        NSColor.white.setFill(); CGRect(x:0,y:0,width:768,height:60).fill()
        NSGraphicsContext.restoreGraphicsState()
        let dark = Reading(direction:.enZh,size:page.size,segments:blocks,otherText:[],pixels:Pixels(darkRep.cgImage!,size:page.size))
        let darkPlan = Typesetter(reading:dark,translations:translations).plan(.replace)
        assert(darkPlan.first!.fill.redComponent < 0.05 && darkPlan.last!.fill.redComponent > 0.95)
        let dense = Reading(direction:.enZh,size:page.size,segments:[Paragraph(lines:[
            TextLine(text:"Keep the roads clear.",rect:CGRect(x:10,y:20,width:235,height:20)),
            TextLine(text:"Do not park here.",rect:CGRect(x:10,y:42,width:235,height:20))
        ])],otherText:[CGRect(x:0,y:63,width:768,height:90),CGRect(x:247,y:0,width:500,height:150)],pixels:nil)
        let denseResult = Typesetter(reading:dense,translations:[0:"保持道路畅通，禁止停车。"]).plan(.bilingual)
        assert(denseResult.first?.runs.count == 2)
        assert(denseResult[0].repairs.count == 2)
        for example in [Example.web,.settings] {
            sample.example = example
            sample.mode = .bilingual
            sample.chosen = IndexSet(integersIn:0..<example.entries.count)
            _ = try image(sample,named:example.rawValue+"-练习")
            let input = Reading(direction:.enZh,size:Example.size,segments:example.entries.map(\.paragraph),otherText:[],
                                pixels:Pixels(example.image(),size:Example.size))
            let target = Dictionary(uniqueKeysWithValues:example.entries.enumerated().map{ ($0.offset,$0.element.translation) })
            for mode in Mode.allCases {
                let paints = Typesetter(reading:input,translations:target).plan(mode)
                assert(paints.count == example.entries.count)
                if mode == .bilingual { assert(paints.allSatisfy { $0.mask == nil || $0.runs.count == 2 }) }
                print(example.rawValue,mode.rawValue,"shown",paints.count,"bilingual",
                      paints.filter { $0.mask == nil || $0.runs.count == 2 }.count)
                for (i,paint) in paints.enumerated() {
                    assert(input.bounds.contains(paint.bounds))
                    assert(!paints.prefix(i).contains { $0.bounds.intersects(paint.bounds) })
                    if example == .web { assert(paint.bounds.maxX < 383 || paint.bounds.minX > 384) }
                    if example == .settings { assert(paint.bounds.maxX <= 700) }
                }
            }
        }
        sample.example = .sky
        func text(_ s:String,_ x:Int,_ y:Int, _ width:Int = 170) -> TextLine {
            TextLine(text:s,rect:CGRect(x:x,y:y,width:width,height:14))
        }
        let columns = OCR.group([text("Turn off the display",0,2),text("Learn more",220,2),
                                 text("when the device is idle.",0,21),text("Privacy",220,21)],source:.english)
        assert(columns.count == 3 && columns[0].text == "Turn off the display when the device is idle.")
        let labels = ["General","Privacy","Appearance","Sign in","Log out","General settings","Cancel",
                      "The general arrived at noon.","The general arrived at noon."].map { Paragraph(lines:[text($0,0,0)]) }
        let prepared = TranslationPlan(Reading(direction:.enZh,size:page.size,segments:labels,otherText:[],pixels:nil))
        assert(prepared.direct[0] == "通用" && prepared.direct[1] == "隐私" && prepared.direct[2] == "外观")
        assert(prepared.pending == ["The general arrived at noon."])
        assert(prepared.positions[prepared.pending[0]] == [7,8])
        assert(["user@example.org","https://example.org"].allSatisfy { ProtectedText.classify($0,source:.english) != .prose })
        let raw = try await OCR.read(original,size:page.size,direction:.enZh)
        print("Vision:",raw.segments.map(\.text))
        guard raw.segments.contains(where: { $0.text.localizedCaseInsensitiveContains("red light") }) else { throw ReaderError.noText }
        let actual = Dictionary(uniqueKeysWithValues:raw.segments.enumerated().compactMap { (idx,paragraph) -> (Int,String)? in
            let y = paragraph.rect.midY
            guard let number = sample.lines.firstIndex(where: { abs($0.rect.midY-y)<10 }) else { return nil }
            return (idx, sample.pairs[number].1)
        })
        let result = Typesetter(reading:raw,translations:actual)
        let overlay = SelectionView(frame:page)
        overlay.choosing = false
        overlay.selection = page
        sample.mode = .bilingual; sample.chosen = []
        window.contentView = overlay
        for mode in Mode.allCases {
            overlay.paints = result.plan(mode)
            assert(overlay.paints.count >= 3)
            assert(overlay.paints.allSatisfy { page.contains($0.bounds) })
            _ = try image(overlay,named:mode == .bilingual ? "vision-both" : "vision-only")
        }
        let status = await LanguageAvailability().status(from: TextLanguage.english.locale, to: TextLanguage.chinese.locale)
        print("System en to zh-Hans:",status)
        if #available(macOS 26,*), status == .installed {
            let session = TranslationSession(installedSource:TextLanguage.english.locale, target:TextLanguage.chinese.locale)
            let translated = try await OfflineTranslation.run(raw, using:session)
            assert(translated.count == raw.segments.count)
            assert(translated.values.contains { $0.range(of:"[一-龥]",options:.regularExpression) != nil })
            let engine = Typesetter(reading:raw,translations:translated)
            for mode in Mode.allCases {
                overlay.paints = engine.plan(mode)
                assert(overlay.paints.count >= 3)
                let layer = try image(overlay,named:"layer")
                try composite(page:original,layer:layer,name:mode == .bilingual ? "system-bilingual" : "system-replace")
            }
            print("System translation passed:",translated.count)
            try await previewCheck()
            try await visionReliability()
            try await selectedApple()
            window.contentView = sample
            sample.livePractice = true
            var feedback = ""
            sample.onStatus = { feedback = $0 }
            let warm = Task { await OCR.prepare() }
            for example in [Example.settings, .web, .sky] {
                sample.example = example
                sample.mouseDown(with:mouse(.leftMouseDown,x:6,y:6))
                sample.mouseUp(with:mouse(.leftMouseUp,x:755,y:279))
                await sample.trial?.value
                print(example.rawValue,feedback)
                assert(feedback.contains("本机实译"))
                _ = try image(sample,named:example.rawValue+"-实译")
                await warm.value
            }
            sample.mouseDown(with:mouse(.leftMouseDown,x:7,y:7))
            sample.mouseUp(with:mouse(.leftMouseUp,x:450,y:270))
            let previous = sample.trial
            sample.keyDown(with:key(53))
            await previous?.value
            assert(sample.trial == nil && previous?.isCancelled == true)
        }
    }
}

extension Checks {
    @MainActor static func checkHome() async throws {
        let domain = "test.lenslate.home."+UUID().uuidString
        let defaults = UserDefaults(suiteName:domain)!
        defer { defaults.removePersistentDomain(forName:domain) }
        let model = AppModel(defaults:defaults)
        assert(model.example == .sky && model.direction == .zhEn)
        model.homeTab = .practice
        func render(_ name:String, dark:Bool = false) throws {
            let home = NSHostingView(rootView:HomeView(app:model))
            let window = NSWindow(contentRect:NSRect(origin:.zero,size:home.fittingSize),
                                  styleMask:.borderless,backing:.buffered,defer:false)
            window.appearance = NSAppearance(named:dark ? .darkAqua : .aqua)
            window.contentView = home
            home.layoutSubtreeIfNeeded()
            guard let sample = model.practiceView else { preconditionFailure("No practice page") }
            if model.practicing { sample.chosen = IndexSet(integersIn:1...3) }
            _ = try image(home,named:name)
            assert(home.bounds.size == NSSize(width:824,height:500), "\(name) \(home.bounds)")
            assert(sample.bounds.size == Example.size)
            assert(sample.prefersDarkPaper == dark)
            if dark {
                sample.chosen = IndexSet(integersIn:1...3)
                sample.prefersDarkPaper = false
                for mode in Mode.allCases {
                    let paints = sample.readingResult!.plan(mode)
                    assert(paints.count == 3 && paints.allSatisfy { $0.fill.redComponent < 0.25 })
                }
                sample.resetReading()
                sample.chosen = IndexSet(integer:1)
                assert(sample.readingResult!.plan(.replace).first!.fill.redComponent > 0.9)
            }
        }
        func renderAccess(_ name:String) throws {
            let panel = NSHostingView(rootView:AccessSettings(app:model))
            let window = NSWindow(contentRect:NSRect(origin:.zero,size:panel.fittingSize),
                                  styleMask:.borderless,backing:.buffered,defer:false)
            window.contentView = panel
            _ = try image(panel,named:name)
            assert(panel.bounds.width == 408 && panel.bounds.height < 360)
        }
        model.languageStatus = { _ in .supported }
        await model.checkLanguages()
        try render("home")
        try renderAccess("home-permissions")
        model.practicing = true
        try render("home-practice")
        model.practicing = false
        model.hasPermission = true
        model.accessibilityReady = true
        model.languageStatus = { _ in .installed }
        await model.checkLanguages()
        try render("home-ready")
        try render("home-dark",dark:true)
        try renderAccess("home-permissions-ready")
        model.hasPermission = false
        model.notice = AppModel.permissionHint
        model.inputShortcut = "⌃ ⌥ ⇧ ⌘ I"
        model.shortcut = "⌃ ⌥ ⇧ ⌘ T"
        model.selectionShortcut = "⌃ ⌥ ⇧ ⌘ D"
        try render("home-warning")
    }

    @MainActor static func checkBrand() throws {
        let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
        let data = try Data(contentsOf:root.appendingPathComponent("Resources/Info.plist"))
        let info = try PropertyListSerialization.propertyList(from:data,format:nil) as! [String:Any]
        assert(info["CFBundleName"] as? String == "译镜" && info["CFBundleDisplayName"] as? String == "译镜")
        assert(info["CFBundleIdentifier"] as? String == "local.zero.InPlaceTranslate")
        assert(info["CFBundlePackageType"] as? String == "APPL")
        assert(info["LSUIElement"] as? Bool != true && info["LSBackgroundOnly"] as? Bool != true)
        assert(info["LSApplicationCategoryType"] as? String == "public.app-category.utilities")
        assert(info["SUFeedURL"] as? String == "https://r8c1.github.io/Lenslate/appcast.xml")
        assert(Data(base64Encoded: info["SUPublicEDKey"] as! String)?.count == 32)
        for key in ["SUVerifyUpdateBeforeExtraction", "SURequireSignedFeed",
                    "SURequireFeedBundleIdentifier", "SUEnableAutomaticChecks"] {
            assert(info[key] as? Bool == true)
        }
        assert(info["SUScheduledCheckInterval"] as? Int == 86400)
        assert(info["SUAutomaticallyUpdate"] as? Bool == false)
        assert(info["SUAllowsPackageUpdates"] as? Bool == false)
        #if arch(arm64)
        let updater = UpdateMenu()
        let menu = NSMenu()
        updater.addItems(to: menu)
        assert(menu.item(withTitle: "检查更新…")?.target != nil)
        assert(menu.item(withTitle: "每天自动检查更新")?.target === updater)
        #endif
        let name = info["CFBundleIconFile"] as! String
        let iconURL = root.appendingPathComponent("Resources/\(name).icns")
        let icon = NSImage(contentsOf:iconURL)!
        let archive = try Data(contentsOf:iconURL)
        // iconutil embeds the master and web-size PNGs without re-encoding.
        let web = "docs/assets/lenslate-a.png"
        for file in ["Artwork/Lenslate.png",web] {
            let png = try Data(contentsOf:root.appendingPathComponent(file))
            assert(archive.range(of:png) != nil, "App and artwork differ: "+file)
        }
        let readme = try String(contentsOf:root.appendingPathComponent("README.md"),encoding:.utf8)
        assert(readme.contains("src=\"\(web)\""))
        for points in [16,32,128,256,512] {
            for scale in [1,2] {
                assert(icon.representations.contains {
                    $0.size == NSSize(width:points,height:points) &&
                    $0.pixelsWide == points * scale && $0.pixelsHigh == points * scale
                })
            }
        }
        let menuIcon = Brand.menuIcon
        assert(menuIcon.isTemplate && menuIcon.accessibilityDescription == "译镜")
        assert(menuIcon.size == NSSize(width:18,height:18))
        // Check the rear outline and the transparent crossbar of the A.
        let bitmap = NSBitmapImageRep(data:menuIcon.tiffRepresentation!)!
        func alpha(_ x:Int,_ y:Int) -> CGFloat {
            bitmap.colorAt(x:(2*x+1)*bitmap.pixelsWide/36,y:(2*y+1)*bitmap.pixelsHigh/36)!.alphaComponent
        }
        assert(alpha(1,6) > 0.75 && alpha(4,6) < 0.25)
        assert(alpha(7,12) > 0.75 && alpha(11,12) < 0.25)
        NSApp.applicationIconImage = icon
        let row = NSView(frame:NSRect(x:0,y:0,width:144,height:36))
        for (index,appearance) in [NSAppearance.Name.aqua,.darkAqua].enumerated() {
            let cell = NSView(frame:NSRect(x:72*index,y:0,width:72,height:36))
            cell.appearance = NSAppearance(named:appearance)
            cell.wantsLayer = true
            cell.layer?.backgroundColor = (index == 0 ? NSColor.white : .black).cgColor
            let symbol = NSImageView(image:Brand.menuIcon)
            symbol.contentTintColor = index == 0 ? .black : .white
            symbol.frame = NSRect(x:26,y:8,width:20,height:20)
            cell.addSubview(symbol)
            row.addSubview(cell)
        }
        let window = NSWindow(contentRect:row.bounds,styleMask:.borderless,backing:.buffered,defer:false)
        window.contentView = row
        _ = try image(row,named:"menu-template")
    }

    @MainActor static func previewCheck() async throws {
        let line = TextLine(text:"Use the arrow keys to move between tabs.",rect:CGRect(x:10,y:10,width:306,height:18))
        let input = Reading(direction:.enZh,size:CGSize(width:540,height:84),segments:[Paragraph(lines:[line])],otherText:[],pixels:nil)
        if #available(macOS 26.4,*) {
            for quality in [false,true] {
                let apple = TranslationDirection.enZh.session(fluent:quality)
                let output = try await Translator.run(input,route:.apple(.enZh),apple:apple)
                assert(output[0]?.isEmpty == false)
                print(quality ? "Apple quality preference" : "Apple speed preference",output[0]!)
            }
        }
        let route = try TranslationRoute.configured(.deepL,direction:.enZh,key:"dummy")
        let final = "终稿 · 按方向键切换标签页。"
        let response = try JSONSerialization.data(withJSONObject:["translations":[["text":final]]])
        var seen = [String]()
        var layout = PageLayout()
        let result = try await Translator.run(input,route:route,previewAvailable:true,transport:{ _ in
            try await Task.sleep(for:.seconds(1))
            return (response,200)
        },onProgress:{ values in
            guard let text = values[0] else { return }
            seen.append(text)
            for mode in [Mode.bilingual,.replace] {
                let shown = layout.update(Typesetter(reading:input,translations:values),mode:mode)
                assert(shown.first?.runs.last?.value.string == text)
            }
        })
        assert(seen.count >= 2 && seen.first != final && seen.last == final && result[0] == final)
        var fallback = ""
        do {
            _ = try await Translator.run(input,route:route,previewAvailable:true,transport:{ _ in
                (Data(),503)
            },onProgress:{ values in fallback = values[0] ?? "" })
            assertionFailure("Missing error message")
        } catch EngineError.status(503) {}
        assert(!fallback.isEmpty && fallback != final)
        print("Preview checks passed: live Apple draft, delayed mock response, both display modes and failure fallback")
    }

    @MainActor static func engineChecks() async throws {
        try enginePreferenceChecks()
        let app = AppModel()
        app.hasPermission = true
        assert(!app.ready && app.route.engine == .apple)
        let deepL = try TranslationRoute.configured(.deepL,direction:.enZh,key:"test:fx")
        let pro = try TranslationRoute.configured(.deepL,direction:.enZh,key:"test")
        let local = try TranslationRoute.configured(.ollama,direction:.enZh,model:"test-model",key:"ignore-me")
        let chat = try TranslationRoute.configured(.chat,direction:.enZh,endpoint:"https://example.org/v1/chat/completions",
                                                   model:"test-model",key:"test")
        assert(deepL.url?.host == "api-free.deepl.com" && pro.url?.host == "api.deepl.com")
        assert(local.key.isEmpty && local.url?.host == "127.0.0.1")
        for endpoint in ["http://example.org/api","https://example.org/","https://user@example.org/chat",
                         "https://example.org/api?key=x","https://example.org/api#secret","file:///tmp/file"] {
            assert((try? TranslationRoute.configured(.chat,direction:.enZh,endpoint:endpoint,model:"m",key:"t")) == nil)
        }
        assert((try? TranslationRoute.configured(.deepL,direction:.enZh,key:" ")) == nil)
        assert((try? TranslationRoute.configured(.deepL,direction:.enZh,key:"one\ntwo")) == nil)
        assert((try? TranslationRoute.configured(.ollama,direction:.enZh,model:"model:cloud")) == nil)

        for route in [deepL,local,chat,TranslationRoute.apple(.enZh)] {
            app.practicing = true
            app.route = route
            assert(!app.practicing)
            if route.engine != .apple { assert(app.ready && app.livePractice) }
            app.languageStatus = { _ in .installed }
            await app.checkLanguages()
            let view = NSHostingView(rootView:EngineSettings(app:app))
            let container = NSWindow(contentRect:NSRect(origin:.zero,size:view.fittingSize),styleMask:.borderless,backing:.buffered,defer:false)
            container.contentView = view
            _ = try image(view,named:"settings-"+route.engine.rawValue)
            app.languageStatus = { _ in .supported }
            await app.checkLanguages()
        }

        func reading(_ strings:[String]) -> Reading {
            let segments = strings.enumerated().map { i,text in
                Paragraph(lines:[TextLine(text:text,rect:CGRect(x:8,y:i*56+8,width:340,height:20))])
            }
            return Reading(direction:.enZh,size:CGSize(width:550,height:strings.count*56),segments:segments,otherText:[],pixels:nil)
        }
        let first = "Select a branch to publish."
        let second = "Changes apply to this branch only."
        let input = reading(["Save",first,second,first])
        let expected = [0:"保存",1:"选择要发布的分支。",2:"更改仅应用于此分支。",3:"选择要发布的分支。"]
        let known = try await Translator.run(reading(["Save As…","Check for updates automatically","Read only"]),
                                              route:deepL,transport:{ _ in fatalError("Known labels must stay local") })
        assert(known == [0:"另存为…",1:"自动检查更新",2:"只读"])
        var changes = [[Int:String]]()
        let translated = try await Translator.run(input,route:deepL,transport:{ request in
            assert(request.httpMethod == "POST")
            assert(request.value(forHTTPHeaderField:"Authorization") == "DeepL-Auth-Key test:fx")
            let body = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            assert(body["target_lang"] as? String == "ZH-HANS")
            assert(body["text"] as? [String] == [first,second])
            assert(body["context"] as? String == first+"\n"+second)
            let reply = ["translations":[["text":expected[1]!],["text":expected[2]!]]]
            return (try JSONSerialization.data(withJSONObject:reply),200)
        },onProgress:{ changes.append($0) })
        assert(translated == expected && changes == [[0:"保存"],expected])

        func reply(_ items:[[String:Any]], local:Bool) throws -> Data {
            let contents = try JSONSerialization.data(withJSONObject:["translations":items])
            let data = ["message":["content":String(decoding:contents,as:UTF8.self)]]
            if local { return try JSONSerialization.data(withJSONObject:data) }
            return try JSONSerialization.data(withJSONObject:["choices":[data]])
        }
        for route in [chat,local] {
            let result = try await Translator.run(input,route:route,transport:{ request in
                let isLocal = route.engine == .ollama
                assert(request.url == route.url)
                assert(request.value(forHTTPHeaderField:"Authorization") == (isLocal ? nil : "Bearer test"))
                let body = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
                assert(body["model"] as? String == "test-model" && body["stream"] as? Bool == false)
                let messages = body["messages"] as! [[String:String]]
                let payload = try JSONSerialization.jsonObject(with:Data(messages[1]["content"]!.utf8)) as! [String:Any]
                let items = payload["items"] as! [[String:Any]]
                assert(items.map { $0["text"] as! String } == [first,second])
                assert((items[0]["id"] as! Int) == 0)
                return (try reply([["id":1,"text":expected[2]!],["id":0,"text":expected[1]!]],local:isLocal),200)
            })
            assert(result == expected)
        }

        let bad:[[[String:Any]]] = [
            [["id":0,"text":"漏段"]],
            [["id":0,"text":"重复"],["id":0,"text":"重复"]],
            [["id":0,"text":"正确"],["id":3,"text":"错位"]],
            [["id":0,"text":" "],["id":1,"text":"空段"]]
        ]
        for items in bad {
            do {
                _ = try await Translator.run(input,route:chat,transport:{ _ in (try reply(items,local:false),200) })
                assertionFailure("Invalid correspondence was accepted")
            } catch EngineError.response {}
        }
        for code in [302,401,403,429,500] {
            do {
                _ = try await Translator.run(input,route:deepL,transport:{ _ in (Data("test-key".utf8),code) })
                assertionFailure("Bad status accepted")
            } catch EngineError.status(let value) { assert(value == code) }
        }
        let lengthy = reading((0..<25).map { "More details on item \($0)" })
        var sizes = [Int]()
        let multi = try await Translator.run(lengthy,route:chat,transport:{ request in
            let body = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            let messages = body["messages"] as! [[String:String]]
            let payload = try JSONSerialization.jsonObject(with:Data(messages[1]["content"]!.utf8)) as! [String:Any]
            assert(!(payload["context"] as! String).isEmpty)
            let items = payload["items"] as! [[String:Any]]
            return (try reply(items.reversed().map { ["id":$0["id"]!,"text":"条目\($0["id"]!)"] },local:false),200)
        },onProgress:{ sizes.append($0.count) })
        assert(multi[24] == "条目 24" && sizes == [12,24,25])
        var layout = PageLayout()
        for mode in [Mode.bilingual,.replace] {
            let old = layout.update(Typesetter(reading:input,translations:[1:"旧译"]),mode:mode)
            assert(old.first?.runs.last?.value.string == "旧译")
        }
        for mode in [Mode.replace,.bilingual] {
            let final = layout.update(Typesetter(reading:input,translations:translated),mode:mode)
            assert(final.count == 4 && final[1].runs.last?.value.string == expected[1])
            for (i,paint) in final.enumerated() { assert(!final.prefix(i).contains { $0.bounds.intersects(paint.bounds) }) }
        }
        let cancelled = Task {
            try await Translator.run(input,route:deepL,transport:{ _ in
                try await Task.sleep(for:.seconds(10)); return (Data(),200)
            })
        }
        await Task.yield()
        cancelled.cancel()
        do { _ = try await cancelled.value; assertionFailure("Cancellation ignored") }
        catch is CancellationError {}
        print("Engine checks passed: request isolation, batch context, response ordering, validation, reflow and cancellation")
    }
}

extension Checks {
    @MainActor static func interactionChecks() async throws {
        let suite = "local.zero.inplace.tests.\(UUID().uuidString)"
        let settings = UserDefaults(suiteName:suite)!
        defer { settings.removePersistentDomain(forName:suite) }
        let region = SavedRegion(display:"internal",size:CGSize(width:1280,height:720),
                                 rect:CGRect(x:15,y:70,width:740,height:340))
        region.save(to:settings)
        let saved = SavedRegion.load(from:settings)!
        assert(saved.matching(display:"internal",size:region.size) == region.rect)
        assert(saved.matching(display:"external",size:region.size) == nil)
        assert(saved.matching(display:"internal",size:CGSize(width:500,height:400)) == nil)
        assert(Shortcut.load(from:settings) == .standard && Shortcut.standard.code == 17)
        var custom = Shortcut(key:"R",control:true,option:false,shift:false,command:true)
        custom.save(to:settings)
        assert(Shortcut.load(from:settings).display == "⌃ ⌘ R" && custom.code == 15)
        custom.control = false; custom.command = false
        assert(!custom.valid)
        custom.save(to:settings)
        assert(Shortcut.load(from:settings).key == "R")
        assert(Set(Shortcut.keys.compactMap { Shortcut(key:$0).code }).count == 36)
        let model = AppModel()
        model.draftShortcut = .standard
        let settingsView = NSHostingView(rootView:ShortcutSettings(app:model))
        let sheet = NSWindow(contentRect:NSRect(origin:.zero,size:settingsView.fittingSize),styleMask:.borderless,backing:.buffered,defer:false)
        sheet.contentView = settingsView
        _ = try image(settingsView,named:"shortcut")
        let example = Example.web
        let cg = example.image()
        let order = [0,3,1,4,2,5]
        let reading = Reading(direction:.enZh,size:Example.size,segments:order.map { example.entries[$0].paragraph },otherText:[],pixels:Pixels(cg,size:Example.size))
        let values = Dictionary(uniqueKeysWithValues:order.enumerated().map { ($0.offset,example.entries[$0.element].translation) })
        let result = Typesetter(reading:reading,translations:values)
        assert(reading.columns == [[0,2,4],[1,3,5]])
        let plan = TranslationPlan(reading)
        assert(plan.sections == [0..<3,3..<6] && plan.pending == example.entries.map { $0.paragraph.text })
        let fake = try TranslationRoute.configured(.deepL,direction:.enZh,key:"test")
        let remote = try await Translator.run(reading,route:fake,transport:{ request in
            let body = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            let texts = body["text"] as! [String]
            assert(texts.count == 3)
            assert(body["context"] as? String == texts.joined(separator:"\n"))
            let entries = texts.map { text in ["text":example.entries.first { $0.paragraph.text == text }!.translation] }
            return (try JSONSerialization.data(withJSONObject:["translations":entries]),200)
        })
        assert(remote == values)

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let english = example.entries.map { $0.paragraph.text }.joined(separator:"\n\n")
        let chinese = example.entries.map(\.translation).joined(separator:"\n\n")
        let paired = example.entries.map { $0.paragraph.text+"\n"+$0.translation }.joined(separator:"\n\n")
        for (kind,value) in [(CopyKind.source,english),(.target,chinese),(.both,paired)] {
            assert(result.copy(kind,to:board))
            assert(board.string(forType:.string) == value)
        }

        let area = SelectionView(frame:CGRect(origin:.zero,size:region.size))
        area.remembered = region.rect
        var selected: CGRect?
        area.onSelected = { selected = $0 }
        func key(_ code:UInt16, _ flags:NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:0,
                             context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code)!
        }
        assert(area.choosing && selected == nil)
        area.keyDown(with:key(36))
        assert(!area.choosing && selected == region.rect)
        area.result = result
        area.paints = result.plan(.bilingual)
        area.installBar()
        assert(!area.bar!.frame.intersects(area.selection))
        var copies = [CopyKind]()
        area.bar?.onCopy = { copies.append($0); return true }
        for modifiers:NSEvent.ModifierFlags in [[.command],[.command,.shift],[.command,.option]] {
            assert(area.performKeyEquivalent(with:key(8,modifiers)))
        }
        assert(copies == [.target,.source,.both])
        var pinned = false
        area.onPin = { pinned = true }
        area.keyDown(with:key(35))
        assert(pinned)
        let incomplete = Typesetter(reading:reading,translations:[3:values[3]!])
        let paints = incomplete.plan(.replace)
        let hit = paints[0].runs.last!.box
        assert(OriginalPreview.hit(at:CGPoint(x:hit.midX,y:hit.midY),paints:paints,reading:reading) == reading.segments[3].text)
        assert(OriginalPreview.hit(at:.zero,paints:paints,reading:reading) == nil)

        if let screen = NSScreen.main {
            let pin = PinnedPanel(result:result,image:NSImage(cgImage:cg,size:Example.size),target:region.rect,screen:screen,mode:.bilingual)
            let view = pin.resultView
            assert(pin.level == .floating && !pin.hidesOnDeactivate && view.pinned)
            assert(view.paints.count == 6 && view.selection.size == Example.size)
            assert(!view.bar!.frame.intersects(view.selection))
            _ = try image(view,named:"pinned")
            let smaller = CGRect(x:-1190,y:-220,width:480,height:300)
            pin.fit(in:smaller)
            assert(smaller.contains(pin.frame) && view.selection.size == Example.size)
            assert(!view.bar!.frame.intersects(view.selection))
            pin.fit(in:screen.visibleFrame)
            assert(screen.visibleFrame.contains(pin.frame) && view.paints.count == 6)
            view.keyDown(with:key(48))
            assert(view.paints.allSatisfy { $0.mask != nil })
            view.keyDown(with:key(49))
            assert(view.peeking)
            var closed = false
            view.onCancel = { closed = true }
            view.keyDown(with:key(53))
            assert(closed)
        }
        print("Interaction checks passed: saved region, shortcuts, column order, hover, three copy formats, pinned panel")
    }
}
