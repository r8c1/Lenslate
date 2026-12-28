import AppKit
import Translation
import SwiftUI

extension Checks {
    @MainActor static func languageChecks() async throws {
        let domain = "test.lenslate.languages."+UUID().uuidString
        let defaults = UserDefaults(suiteName:domain)!
        defer { defaults.removePersistentDomain(forName:domain) }
        assert(TranslationDirection.load(from:defaults) == .zhEn)
        defaults.set(true,forKey:"fluent")
        assert(TranslationDirection.load(from:defaults) == .enZh)
        defaults.removeObject(forKey:"fluent")
        let model = AppModel(defaults:defaults)
        model.hasPermission = true
        model.languageStatus = { direction in
            switch direction {
            case .zhEn, .enZh: return .installed
            case .zhJa: return .supported
            default: return .unsupported
            }
        }
        await model.checkLanguages()
        model.prepare()
        assert(model.ready && !model.downloading)
        let first = model.route
        model.select(.jaZh)
        assert(!model.ready && model.route.id != first.id)
        await model.languageRefresh?.value
        model.prepare()
        assert(model.unsupported && !model.downloading)
        model.select(.zhJa)
        await model.languageRefresh?.value
        assert(!model.ready && !model.unsupported && !model.downloading)
        model.prepare()
        assert(model.configuration?.source == TextLanguage.chinese.locale)
        assert(model.configuration?.target == TextLanguage.japanese.locale)
        model.select(.enZh)
        assert(model.direction == .zhJa && AppModel(defaults:defaults).direction == .zhJa)
        try await testDirectionChange(defaults)
        let cloud = try TranslationRoute.configured(.deepL,direction:.zhJa,key:"mock")
        let changed = cloud.changingDirection(to:.jaZh)
        assert(changed.id != cloud.id && changed.url == cloud.url && changed.key == cloud.key)
        assert(TranslationDirection.zhJa.finish("第3章の設定") == "第3章の設定")
        assert(ProtectedText.classify("请点击 Save 下载 PDF。",source:.chinese) == .prose)
        assert(ProtectedText.classify("設定",source:.japanese) == .prose)
        assert(ProtectedText.classify("メニュー",source:.japanese) == .prose)
        assert(ProtectedText.classify("設定を開く",source:.chinese) == .obstacle)
        assert(ProtectedText.classify("Save",source:.chinese) == .obstacle)
        assert(ProtectedText("请使用--token secret123 进行验证").masked == "请使用ZXQ1001XZ 进行验证")
        let protected = Reading(direction:.zhEn,selectedText:"访问 https://example.org 后继续。\ngit status\n/var/tmp/test")
        assert(protected.verbatim == [1,2] && TranslationPlan(protected).pending == ["访问 ZXQ1001XZ 后继续。"])
        let wrapped = OCR.group([
            TextLine(text:"请明天下午三点前",rect:CGRect(x:5,y:5,width:120,height:16)),
            TextLine(text:"把报告发给我。",rect:CGRect(x:5,y:25,width:108,height:16))
        ],source:.chinese)
        assert(wrapped.count == 1 && wrapped[0].text == "请明天下午三点前把报告发给我。")
        let apple = await TextLanguage.systemLanguages()
        let languages = TextLanguage.choices(for:.chat,apple:apple)
        let recognized = apple.filter { OCR.identifier($0) != nil }
        print("System:",apple.map(\.rawValue),"OCR:",recognized.count,"model choices:",languages.count)
        assert(TextLanguage("zh-TW") == .traditional)
        assert(TextLanguage("en-GB").deepLTarget == "EN-GB")
        assert(TextLanguage("zh-Hant").deepLTarget == "ZH-HANT")
        assert(TextLanguage("pt").deepLTarget == "PT-BR")
        assert(TextLanguage("fr").matches("法语") && TextLanguage("fr").matches("francais"))
        assert(TextLanguage("de").matches("German") && TextLanguage("ko").matches("ko"))
        assert(!TextLanguage("ko").matches("法语"))
        assert(TranslationDirection(rawValue:"zhEn") == .zhEn)
        assert(TranslationDirection(rawValue:"en>en-GB") == nil)
        assert(TranslationDirection(rawValue:"zh-Hant>zh-Hans") == nil)
        assert(TextLanguage("fr").recognitionLanguage(in:["en-US","fr-FR"]) == "fr-FR")
        assert(TextLanguage("ar-AE").recognitionLanguage(in:["ar-SA"]) == "ar-SA")
        assert(TextLanguage("de").recognitionLanguage(in:["en-US"]) == nil)
        assert(TextLanguage.traditional.recognitionLanguage(in:["zh-Hans"]) == nil)
        assert(ProtectedText.classify("Été à Zürich",source:TextLanguage("fr")) == .prose)
        assert(ProtectedText.classify("äöü",source:TextLanguage("de")) == .prose)
        for language in languages {
            let direction = TranslationDirection.zhEn.choosingSource(language)
            assert(direction.source == language && direction.source.code != direction.target.code)
            assert(TranslationDirection(rawValue:direction.rawValue) == direction)
            assert(ProtectedText.classify(language.sample,source:language) == .prose,language.rawValue)
        }
        let dynamic = AppModel(defaults:defaults)
        dynamic.systemLanguages = { apple }
        dynamic.languageStatus = { pair in pair == .zhEn || pair == .enZh ? .installed : .supported }
        await dynamic.loadLanguages()
        await dynamic.languageRefresh?.value
        if !apple.isEmpty { assert(dynamic.languages == apple) }
        dynamic.select(.zhEn)
        await dynamic.languageRefresh?.value
        if !apple.isEmpty {
            let list = NSHostingView(rootView:LanguageList(app:dynamic,source:false,close:{}))
            let host = NSWindow(contentRect:NSRect(origin:.zero,size:list.fittingSize),
                                styleMask:.borderless,backing:.buffered,defer:false)
            host.contentView = list
            list.layoutSubtreeIfNeeded()
            _ = try image(list,named:"language-menu")
        }
        let french = TextLanguage("fr"), german = TextLanguage("de")
        dynamic.select(dynamic.direction.choosingSource(french))
        dynamic.select(dynamic.direction.choosingTarget(german))
        await dynamic.languageRefresh?.value
        assert(dynamic.direction.source == french && dynamic.direction.target == german)
        assert(TranslationDirection.load(from:defaults) == dynamic.direction)
        dynamic.prepare()
        assert(dynamic.configuration?.source == french.locale && dynamic.configuration?.target == german.locale)
        var directions: [TranslationDirection] = [.zhEn,.enZh,.zhJa,.jaZh]
        for pair in ["en>fr","fr>de","de>ja","ko>zh-Hans","zh-Hant>en","ru>es","es>en","ar-AE>fr","hi>en","th>en"] {
            let direction = TranslationDirection(rawValue:pair)!
            if OCR.identifier(direction.source) != nil { directions.append(direction) }
        }
        for language in recognized where !directions.contains(where: { $0.source == language }) {
            directions.append(TranslationDirection.enZh.choosingSource(language))
        }
        for direction in directions {
            assert(direction.reversed.reversed == direction)
            for language in languages {
                assert(direction.choosingSource(language).source == language)
                assert(direction.reversed.choosingSource(language).reversed.target == language)
            }
            try await testDirection(direction)
        }
    }

    @MainActor private static func testDirectionChange(_ defaults:UserDefaults) async throws {
        let model = AppModel(defaults:defaults)
        var late:CheckedContinuation<LanguageAvailability.Status,Never>?
        model.languageStatus = { direction in
            if direction == .enZh { return await withCheckedContinuation { late = $0 } }
            return .supported
        }
        model.select(.enZh)
        let old = model.languageRefresh
        for _ in 0..<100 where late == nil { await Task.yield() }
        assert(late != nil)
        model.languageStatus = { _ in .supported }
        model.select(.zhJa)
        await model.languageRefresh?.value
        late?.resume(returning:.installed)
        await old?.value
        assert(!model.languagesReady && model.availability[.enZh] != .installed)
        let card = SelectionController(visible:false)
        card.trusted = { true }
        card.frontmost = { 123456 }
        card.route = { model.route }
        card.fetch = { _ in SelectedText(text:"你好，世界。",bounds:nil) }
        card.languageStatus = { direction in
            assert(direction == .zhJa)
            return .supported
        }
        card.languagesReady = { true }
        card.start()
        try await wait(card,for:.problem(.language))
        assert(!model.downloading)
        card.stop()
        model.route = try TranslationRoute.configured(.deepL,direction:.zhJa,key:"mock")
        card.transport = { _ in fatalError("A changed direction must invalidate confirmation") }
        card.start()
        try await wait(card,for:.confirm)
        let oldCard = card.current!
        model.select(.zhEn)
        oldCard.command?(.confirm)
        assert(card.current == nil)
        await model.languageRefresh?.value
    }

    @MainActor private static func testDirection(_ direction:TranslationDirection) async throws {
        let codes: (String,String)
        switch direction {
        case .zhEn: codes = ("ZH","EN-US")
        case .zhJa: codes = ("ZH","JA")
        case .enZh: codes = ("EN","ZH-HANS")
        case .jaZh: codes = ("JA","ZH-HANS")
        default: codes = (direction.source.deepLSource,direction.target.deepLTarget)
        }
        let source = direction.source.sample, expected = direction.finish(direction.target.sample)
        let route = try TranslationRoute.configured(.deepL,direction:direction,key:"mock",preview:false)
        let mock:TranslationAPI.Transport = { request in
            let body = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            assert(body["source_lang"] as? String == codes.0 && body["target_lang"] as? String == codes.1)
            let texts = body["text"] as! [String]
            let reply = ["translations":texts.map { _ in ["text":expected] }]
            return (try JSONSerialization.data(withJSONObject:reply),200)
        }
        let card = SelectionController(visible:false,route:route)
        defer { card.stop() }
        card.trusted = { true }
        card.frontmost = { 123456 }
        card.fetch = { _ in SelectedText(text:source,bounds:nil) }
        card.transport = mock
        card.start()
        try await wait(card,for:.confirm)
        card.current?.command?(.confirm)
        try await wait(card,for:.finished)
        assert(card.current?.result?.text(for:.target) == expected)
        let local = try TranslationRoute.configured(.ollama,direction:direction,model:"mock")
        let llm = try await Translator.run(Reading(direction:direction,selectedText:source),route:local,transport:{ request in
            let body = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            let instruction = (body["messages"] as! [[String:String]])[0]["content"]!
            assert(instruction.contains(direction.source.name+"翻译成"+direction.target.name))
            let json = ["translations":[["id":0,"text":expected] as [String:Any]]]
            let content = String(decoding:try JSONSerialization.data(withJSONObject:json),as:UTF8.self)
            return (try JSONSerialization.data(withJSONObject:["message":["content":content]]),200)
        })
        assert(llm[0] == expected)

        // Use an in-memory fixture, never a desktop image or a download request.
        let practice = PracticeView(frame:CGRect(origin:.zero,size:Example.size))
        practice.route = route
        for example in direction.hasDetailedExamples ? Example.allCases : [.sky] {
            practice.example = example
            practice.chosen = IndexSet(integersIn:0..<(example == .sky ? 4 : example.entries.count))
            let page = practice.readingResult!
            assert(page.reading.direction == direction && page.reading.verbatim.isEmpty)
            assert(page.reading.segments.allSatisfy { page.reading.bounds.contains($0.rect) })
            for mode in Mode.allCases {
                let paints = page.plan(mode)
                assert(!paints.isEmpty && paints.allSatisfy { page.reading.bounds.contains($0.bounds) })
                for (index,paint) in paints.enumerated() {
                    assert(!paints.prefix(index).contains { $0.bounds.intersects(paint.bounds) })
                }
            }
            _ = try image(practice,named:"\(direction.source.rawValue)-\(direction.target.rawValue)-\(example.rawValue)")
            practice.resetReading()
        }
        practice.example = .sky
        let page = try await OCR.readInteractive(practice.sampleImage(),size:Example.size,direction:direction)
        let plan = TranslationPlan(page)
        assert(page.direction == direction && !plan.pending.isEmpty)
        let output = try await Translator.run(page,route:route,transport:mock)
        assert(output.values.contains(expected))
        let partial = Typesetter(reading:page,translations:[:],routeID:route.id)
        let first = plan.positions[plan.pending[0]]!.first!
        let retry = try await partial.retry(first,route:route,transport:mock)
        assert(retry.translations[first] == expected)
        let status = await direction.status()
        print(direction.title, "selection + OCR + mock:",plan.pending.count,"Apple:",status)
        if #available(macOS 26,*), status == .installed {
            let apple = TranslationRoute.apple(direction)
            let translated = try await Translator.run(page,route:apple)
            let result = Typesetter(reading:page,translations:translated)
            assert(!result.plan(.bilingual).isEmpty && !result.plan(.replace).isEmpty)
            card.route = { apple }
            card.start()
            try await wait(card,for:.finished)
            let target = card.current!.result!.text(for:.target)
            assert(!target.isEmpty && target != source)
            print(direction.title,"Apple selection:",target,"OCR:",translated.count)
            if direction == .zhEn {
                let window = NSWindow(contentRect:practice.bounds,styleMask:.borderless,backing:.buffered,defer:false)
                window.contentView = practice
                practice.route = apple
                practice.livePractice = true
                func drag(_ type:NSEvent.EventType,_ y:CGFloat) -> NSEvent {
                    NSEvent.mouseEvent(with:type,location:CGPoint(x:type == .leftMouseDown ? 10 : 458,y:practice.bounds.height-y),
                        modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:1,
                        clickCount:1,pressure:1)!
                }
                practice.mouseDown(with:drag(.leftMouseDown,92))
                practice.mouseUp(with:drag(.leftMouseUp,250))
                await practice.trial?.value
                guard let shown = practice.readingResult else { throw ReaderError.translation }
                assert(shown.reading.direction == .zhEn && shown.translations.count >= 2)
                assert(shown.text(for:.target).contains { $0.isASCII && $0.isLetter })
                _ = try image(practice,named:"zhEn-live")
            }
        }
    }
}
