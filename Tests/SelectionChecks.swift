import AppKit
import Translation
import SwiftUI

private final class SampleSource: SelectionSource {
    var secret = false
    var reads = 0
    var moved = false
    var selection: String? = "configuration"
    var length: Int? = 13
    func checkFocus() throws {
        if secret { throw SelectionFailure.protected }
        if moved && reads > 0 { throw SelectionFailure.changed }
    }
    func range() -> CFRange? { length.map { CFRange(location:108,length:$0) } }
    func selectedText(in range:CFRange?) -> String? { reads += 1; return selection }
    func bounds(for range:CFRange?) -> CGRect? { range == nil ? nil : CGRect(x:360,y:450,width:120,height:23) }
}

extension Checks {
    @MainActor static func selectionChecks() async throws {
        let suite = "test.lenslate.selection."+UUID().uuidString
        let preferences = UserDefaults(suiteName:suite)!
        defer { preferences.removePersistentDomain(forName:suite) }
        let selection = Shortcut.load(.selection,from:preferences)
        assert(selection.key == "D" && selection.option && !selection.shift && selection.code == 2)
        let previous = Shortcut(key:"E",control:true,option:false,shift:false)
        previous.save(to:preferences)
        assert(Shortcut.load(.capture,from:preferences) == previous && Shortcut.load(.selection,from:preferences) == selection)
        let alternate = Shortcut(key:"W",option:true,shift:true)
        alternate.save(.selection,to:preferences)
        assert(Shortcut.load(.selection,from:preferences) == alternate && Shortcut.load(from:preferences) == previous)
        var bindings = ShortcutBindings()
        assert(bindings.install(selection,for:.capture) { $0 == 1 })
        assert(!bindings.install(selection,for:.selection) { _ in fatalError("Duplicate shortcut") })
        assert(bindings.install(alternate,for:.selection) { $0 == 2 })
        assert(!bindings.install(previous,for:.selection) { _ in false })
        assert(bindings.keys[.selection] == alternate && bindings.action(for:2) == .selection)
        assert(bindings.install(previous,for:.capture) { $0 == 3 })
        assert(bindings.action(for:3) == .capture && bindings.action(for:1) == nil)
        let source = SampleSource()
        source.secret = true
        do { _ = try SelectionReader.read(source); assertionFailure() } catch SelectionFailure.protected {}
        assert(source.reads == 0)
        source.secret = false
        source.length = 0
        do { _ = try SelectionReader.read(source); assertionFailure() } catch SelectionFailure.empty {}
        assert(source.reads == 0)
        source.length = nil
        let valid = try SelectionReader.read(source)
        assert(valid.text == "configuration" && valid.bounds == nil)
        source.selection = nil
        do { _ = try SelectionReader.read(source); assertionFailure() } catch SelectionFailure.unsupported {}
        source.selection = "   \n"
        do { _ = try SelectionReader.read(source); assertionFailure() } catch SelectionFailure.empty {}
        source.selection = "Changed"
        source.reads = 0
        source.moved = true
        do { _ = try SelectionReader.read(source); assertionFailure() } catch SelectionFailure.changed {}

        let screens = [CGRect(x:0,y:42,width:1440,height:828),CGRect(x:-1920,y:110,width:1920,height:1050)]
        for size in [CGSize(width:400,height:224),CGSize(width:528,height:520)] {
            for b in [nil,.zero,CGRect(x:-1450,y:-130,width:50,height:28),CGRect(x:1410,y:848,width:30,height:10)] as [CGRect?] {
                let anchor = SelectionAnchor(bounds:b,mouse:CGPoint(x:-1900,y:1130),primaryTop:900,screens:screens)
                let box = anchor.frame(size:size)
                assert(anchor.screen == screens[b?.minX == 1410 ? 0 : 1])
                assert(anchor.screen.contains(box))
                let second = anchor.frame(size:size,avoiding:box)
                assert(anchor.screen.contains(second) && !second.intersects(box))
                if b?.minX == -1450 { assert(anchor.rect.minY == 1002 && box.maxY < anchor.rect.minY) }
            }
        }
        checkSelectionMovement()
        let card = SelectionController(visible:false,route:.apple(.enZh))
        var permits = false, snapshots = 0
        var pid:pid_t = 123456
        let model = AppModel()
        var recording = true
        model.screenAccess = { recording }
        model.selectionAccess = { permits }
        model.languageStatus = { _ in .installed }
        model.refreshAccess()
        assert(!model.accessibilityReady && model.hasPermission)
        model.captureBlocked()
        recording = false
        permits = true
        model.refreshAccess()
        assert(model.accessibilityReady && !model.hasPermission && model.notice == AppModel.permissionHint)
        recording = true
        model.refreshAccess()
        assert(model.hasPermission && model.notice.isEmpty)
        model.notice = "请更换快捷键"
        model.refresh()
        try await Task.sleep(for:.milliseconds(10))
        assert(model.languagesReady && model.notice == "请更换快捷键")
        permits = false
        card.onAccessChange = { model.accessibilityReady = $0 }
        card.trusted = { permits }
        card.frontmost = { pid }
        card.onCapture = { snapshots += 1 }
        card.fetch = { _ in fatalError("Read before permission") }
        card.transport = { _ in fatalError("Unconfirmed external transfer") }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("unchanged",forType:.string)
        card.start()
        assert(card.current?.phase == .problem(.permission))
        _ = try image(card.live!.contentView!,named:"selection-permission")
        card.current?.command?(.capture)
        assert(snapshots == 0)
        permits = true
        for error in [SelectionFailure.protected,.empty,.unsupported,.changed] {
            card.fetch = { _ in throw error }
            card.start()
            try await wait(card,for:.problem(error))
            card.current?.command?(.capture)
        }
        assert(snapshots == 2 && board.string(forType:.string) == "unchanged")
        let routes = [try TranslationRoute.configured(.deepL,direction:.enZh,key:"test",preview:false),
            try TranslationRoute.configured(.ollama,direction:.enZh,model:"test",preview:false),
            try TranslationRoute.configured(.chat,direction:.enZh,endpoint:"https://example.org/chat",model:"test",key:"test",preview:false)]
        let text = "Save\r\n\r\nDo not delete https://private.example/file."
        let plain = Reading(direction:.enZh,selectedText:text)
        assert(plain.pixels == nil && plain.columns == [[0,1]])
        assert(OfflineTranslation.technicalWord(" Configuration ") == "配置")
        assert(OfflineTranslation.technicalWord("Open the configuration file.") == nil)
        assert(OfflineTranslation.technicalWord("Save") == nil)
        let plan = TranslationPlan(plain)
        assert(plan.direct.isEmpty && plan.pending == ["Save","Do not delete ZXQ1001XZ."])
        card.fetch = { _ in SelectedText(text:text,bounds:nil) }
        card.route = { routes[0] }
        card.start()
        try await wait(card,for:.confirm)
        assert(model.accessibilityReady)
        permits = false
        card.current?.command?(.confirm)
        assert(card.current?.phase == .problem(.permission) && card.current?.result == nil)
        assert(!model.accessibilityReady)
        permits = true
        let longText = (1...14).map { "Read chapter \($0) in the book." }.joined(separator:"\n")
        card.fetch = { _ in SelectedText(text:longText,bounds:nil) }
        var batches = 0
        card.transport = { request in
            batches += 1
            assert(batches == 1)
            permits = false
            let body = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            let items = body["text"] as! [String]
            let reply = ["translations":items.map { ["text":"译文 "+$0] }]
            return (try JSONSerialization.data(withJSONObject:reply),200)
        }
        card.start()
        try await wait(card,for:.confirm)
        card.current?.command?(.confirm)
        try await wait(card,for:.problem(.permission))
        assert(batches == 1 && card.current?.result == nil && !model.accessibilityReady)
        permits = true
        card.fetch = { _ in SelectedText(text:text,bounds:nil) }
        for route in routes {
            card.route = { route }
            var calls = 0
            card.transport = { request in
                calls += 1
                assert(request.url == route.url)
                let data = request.httpBody!
                assert(!String(decoding:data,as:UTF8.self).contains("private.example"))
                let body = try JSONSerialization.jsonObject(with:data) as! [String:Any]
                let values = ["保存","不要删除 ZXQ1001XZ。"]
                if route.engine == .deepL {
                    assert(body["text"] as? [String] == plan.pending)
                    assert(body["context"] as? String == plan.pending.joined(separator:"\n"))
                    return (try JSONSerialization.data(withJSONObject:["translations":values.map { ["text":$0] }]),200)
                }
                let messages = body["messages"] as! [[String:String]]
                let payload = try JSONSerialization.jsonObject(with:Data(messages[1]["content"]!.utf8)) as! [String:Any]
                let items = payload["items"] as! [[String:Any]]
                assert(payload["context"] as? String == "" && items.compactMap { $0["text"] as? String } == plan.pending)
                let output = try JSONSerialization.data(withJSONObject:["translations":[["id":1,"text":values[1]],
                                                                                         ["id":0,"text":values[0]]]])
                let answer = ["message":["content":String(decoding:output,as:UTF8.self)]]
                if route.engine == .ollama { return (try JSONSerialization.data(withJSONObject:answer),200) }
                return (try JSONSerialization.data(withJSONObject:["choices":[answer]]),200)
            }
            card.start()
            try await wait(card,for:.confirm)
            assert(card.current?.destination == route.url?.absoluteString && calls == 0)
            card.current?.command?(.close)
            assert(card.current == nil && calls == 0)
            card.start()
            try await wait(card,for:.confirm)
            _ = try image(card.live!.contentView!,named:"selection-confirm")
            card.current?.command?(.confirm)
            card.current?.command?(.confirm)
            try await wait(card,for:.finished)
            assert(calls == 1 && board.string(forType:.string) == "unchanged")
            let result = card.current!
            let translated = "不要删除 https://private.example/file。"
            for (kind,value) in [(CopyKind.source,text),(.target,"保存\n\n"+translated),
                                 (.both,"Save\n保存\n\nDo not delete https://private.example/file.\n"+translated)] {
                result.copy(kind,to:board)
                assert(board.string(forType:.string) == value)
            }
            board.clearContents(); board.setString("unchanged",forType:.string)
            let original = card.live!.frame
            result.command?(.expand)
            assert(card.live!.frame.height > original.height)
            _ = try image(card.live!.contentView!,named:"selection-expanded")
            result.command?(.pin)
            assert(card.current == nil && card.pinned?.card === result)
            for error in [EngineError.timeout,.connection] {
                card.transport = { _ in throw error }
                card.start()
                try await wait(card,for:.confirm)
                card.current?.command?(.confirm)
                try await wait(card,for:.failed(error.localizedDescription))
                assert(card.pinned?.card === result)
            }
            card.pinned?.cancelOperation(nil)
            assert(card.pinned == nil)
            card.transport = { _ in
                try await Task.sleep(for:.seconds(8))
                fatalError("Cancelled request continued")
            }
            card.start()
            try await wait(card,for:.confirm)
            card.current?.command?(.confirm)
            try await Task.sleep(for:.milliseconds(10))
            card.stop()
            assert(card.current == nil)
        }
        card.transport = { _ in fatalError("Wrong route or changed app") }
        card.start()
        try await wait(card,for:.confirm)
        pid += 1
        card.current?.command?(.confirm)
        assert(card.current == nil)
        card.start()
        try await wait(card,for:.confirm)
        card.route = { routes[0] }
        card.current?.command?(.confirm)
        assert(card.current == nil)
        card.start()
        try await wait(card,for:.confirm)
        pid += 1
        card.environmentChanged()
        assert(card.current == nil)
        try await rapidSelections(card)
        print("Selection checks passed: permissions, protection, shortcuts, geometry, confirmation, 3 mock routes, copy, pin, 20 cancellations")
    }

    @MainActor private static func checkSelectionMovement() {
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let mouse = CGPoint(x:visible.midX,y:visible.midY)
        let card = SelectionCard(pid:123456,route:.apple(.enZh),mouse:mouse)
        let anchor = SelectionAnchor(bounds:nil,mouse:mouse,primaryTop:visible.maxY,screens:[visible])
        card.anchor = anchor
        card.result = Typesetter(reading:Reading(direction:.enZh,selectedText:"First.\nSecond."),translations:[:])
        card.phase = .confirm
        let panel = SelectionPanel(card:card)
        defer { panel.dismiss() }
        panel.resize()
        let host = panel.contentView!
        func draggable(_ x:CGFloat,_ fromTop:CGFloat) -> Bool {
            host.layoutSubtreeIfNeeded()
            return host.hitTest(CGPoint(x:x,y:host.frame.maxY-fromTop)) is SelectionDragArea.DragView
        }
        assert(draggable(60,24) && draggable(230,8))
        assert(!draggable(60,85) && !draggable(host.frame.width-27,24))
        card.phase = .translating
        panel.resize()
        let automatic = anchor.frame(size:panel.frame.size)
        assert(abs(panel.frame.minX-automatic.minX) < 1 && abs(panel.frame.minY-automatic.minY) < 1,
               "Before a drag expected \(automatic), got \(panel.frame)")
        let top = CGPoint(x:visible.minX+16,y:visible.maxY-18)
        NotificationCenter.default.post(name:NSWindow.willMoveNotification,object:panel)
        panel.setFrameTopLeftPoint(top)
        card.phase = .finished
        for expanded in [false,true,false] {
            card.expanded = expanded
            panel.resize()
            assert(panel.frame.minX == top.x && panel.frame.maxY == top.y)
            assert(draggable(48,24) && !draggable(host.frame.width-53,24))
        }
        card.pinned = true
        panel.resize()
        assert(draggable(215,24) && !draggable(host.frame.width-27,24))
        assert(panel.frame.minX == top.x && panel.frame.maxY == top.y)
    }

    @MainActor static func selectedApple() async throws {
        let selection = SelectionController(visible:false,route:.apple(.enZh))
        selection.trusted = { true }
        selection.frontmost = { 123456 }
        selection.languagesReady = { true }
        for (name,text) in [("word","configuration"),("sentence","Keep a local copy of the article."),
                            ("paragraph","Choose an article to read.\nThen save it to your reading list.\nDo not delete the 20 MB file from https://example.com.")] {
            selection.fetch = { _ in SelectedText(text:text,bounds:nil) }
            selection.start()
            try await wait(selection,for:.finished)
            let result = selection.current!.result!
            assert(result.text(for:.source) == text)
            if name == "word" { assert(result.text(for:.target) == "配置") }
            if name == "paragraph" {
                assert(result.translations.count == 3)
                selection.current?.command?(.expand)
            }
            _ = try image(selection.live!.contentView!,named:"selection-"+name)
        }
        selection.stop()
        print("Apple selection: word, sentence and multi-paragraph text passed")
    }

    @MainActor private static func rapidSelections(_ controller:SelectionController) async throws {
        var generation = 0
        controller.fetch = { _ in SelectedText(text:"Section \(generation)",bounds:nil) }
        var late = [CheckedContinuation<Void,Never>]()
        controller.transport = { _ in
            let number = generation
            if number % 2 == 0 { await withCheckedContinuation { late.append($0) } }
            let json = ["translations":[["text":"段落 \(number)"]]]
            return (try JSONSerialization.data(withJSONObject:json),200)
        }
        for step in 0..<20 {
            generation = step*2
            controller.start()
            try await wait(controller,for:.confirm)
            controller.current?.command?(.confirm)
            for _ in 0..<100 where late.isEmpty { try await Task.sleep(for:.milliseconds(2)) }
            assert(late.count == 1)
            generation += 1
            controller.start()
            try await wait(controller,for:.confirm)
            controller.current?.command?(.confirm)
            try await wait(controller,for:.finished)
            late.removeFirst().resume()
            try await Task.sleep(for:.milliseconds(5))
            assert(controller.current?.result?.text(for:.target) == "段落 \(generation)")
            controller.live?.cancelOperation(nil)
            assert(controller.current == nil)
        }
    }

    @MainActor static func wait(_ controller:SelectionController,for phase:SelectionPhase) async throws {
        for _ in 0..<500 {
            if controller.current?.phase == phase { return }
            try await Task.sleep(for:.milliseconds(5))
        }
        print("Unexpected phase",String(describing:controller.current?.phase))
        throw SelectionFailure.timeout
    }
}
