import AppKit
import SwiftUI
import Translation

extension Checks {
    @MainActor private static func inputShortcutChecks() throws {
        let domain = "test.lenslate.input.shortcut."+UUID().uuidString
        let defaults = UserDefaults(suiteName:domain)!
        defer { defaults.removePersistentDomain(forName:domain) }
        let key = Shortcut.load(.input,from:defaults)
        assert(key.display == "⌥ ⇧ I" && key.code == 34)
        let custom = Shortcut(key:"J",control:true,option:false,shift:false,command:true)
        custom.save(.input,to:defaults)
        assert(TranslationDirection.load(from:defaults) == .zhEn)
        assert(Shortcut.load(.capture,from:defaults) == .standard)
        assert(Shortcut.load(.selection,from:defaults) == ShortcutAction.selection.initial)
        let model = AppModel(defaults:defaults)
        model.showShortcut(.input)
        assert(model.inputShortcut == custom.display && model.draftShortcut == custom)
        assert(model.shortcutAction == .input && model.editingShortcut)
        let settings = NSHostingView(rootView:ShortcutSettings(app:model))
        let window = NSWindow(contentRect:NSRect(origin:.zero,size:settings.fittingSize),
                              styleMask:.borderless,backing:.buffered,defer:false)
        window.contentView = settings
        _ = try image(settings,named:"input-shortcut")

        var bindings = ShortcutBindings()
        for action in ShortcutAction.allCases {
            assert(bindings.install(action.initial,for:action) { _ in true })
        }
        for other in [ShortcutAction.capture,.selection] {
            assert(!bindings.install(other.initial,for:.input) { _ in fatalError("Duplicate shortcut") })
        }
        assert(!bindings.install(custom,for:.input) { _ in false })
        assert(bindings.keys[.input] == key && bindings.action(for:3) == .input)
        assert(bindings.install(custom,for:.input) { _ in true })
        assert(bindings.action(for:3) == nil && bindings.action(for:4) == .input)

        // An existing custom binding wins over the new default on upgrade.
        var upgraded = ShortcutBindings()
        for action in ShortcutAction.allCases {
            _ = upgraded.install(action == .selection ? key : action.initial,for:action) { _ in true }
        }
        assert(upgraded.keys[.selection] == key && upgraded.keys[.input] == nil)
    }

    @MainActor static func inputChecks() async throws {
        try inputShortcutChecks()
        try await automaticInputChecks()
        let domain = "test.lenslate.input."+UUID().uuidString
        let defaults = UserDefaults(suiteName:domain)!
        defer { defaults.removePersistentDomain(forName:domain) }
        let model = AppModel(defaults:defaults)
        assert(AppModel.HomeTab.allCases.first == .input && model.homeTab == .input)
        model.screenAccess = { fatalError("Input should not request screen access") }
        model.selectionAccess = { fatalError("Input should not request accessibility access") }
        model.languageStatus = { _ in .supported }
        await model.checkLanguages()
        let input = model.input
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("unchanged",forType:.string)
        input.source = "你好"
        model.translateInput()
        assert(!model.textReady && input.request == nil && input.source == "你好")
        model.route = try TranslationRoute.configured(.deepL,direction:.zhEn,key:"test")
        await model.languageRefresh?.value
        assert(model.textReady && !model.ready && !model.accessibilityReady)
        for blank in ["", "  \t\n　", "https://example.com", "git status", "English only"] {
            input.source = blank
            model.translateInput()
            assert(input.request == nil && input.result.isEmpty)
            input.copy(to:board)
            assert(board.string(forType:.string) == "unchanged")
        }

        let text = "你好！\n\n请访问 https://example.org 。\n  123\nHello\n你好！"
        let expected = "Hello!\n\nVisit https://example.org.\n  123\nHello\nHello!"
        input.source = text
        assert(input.request == nil && input.failure.isEmpty)
        model.translateInput()
        let first = input.request!
        model.translateInput()
        assert(input.request?.id == first.id)
        await input.run(first) { request in
            let body = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            assert(body["source_lang"] as? String == "ZH" && body["target_lang"] as? String == "EN-US")
            assert(body["text"] as? [String] == ["你好！","请访问 ZXQ1001XZ 。"])
            assert(!String(decoding:request.httpBody!,as:UTF8.self).contains("example.org"))
            return (Data(#"{"translations":[{"text":"Hello!"},{"text":"Visit ZXQ1001XZ."}]}"#.utf8),200)
        }
        assert(input.result == expected && input.request == nil && input.failure.isEmpty)
        assert(board.string(forType:.string) == "unchanged")
        input.copy(to:board)
        assert(input.copySucceeded == true && board.string(forType:.string) == expected)
        input.source = "请明天回复。"
        assert(input.result.isEmpty && input.copySucceeded == nil)
        model.translateInput()
        await input.run(input.request!) { _ in (Data(),429) }
        assert(!input.failure.isEmpty && input.result.isEmpty && input.request == nil)
        input.copy(to:board)
        assert(board.string(forType:.string) == expected)

        // Change the source and resubmit while a previous response is in flight.
        model.translateInput()
        await input.run(input.request!) { _ in
            await MainActor.run {
                input.source = "谢谢。"
                model.translateInput()
            }
            return (Data(#"{"translations":[{"text":"Late reply."}]}"#.utf8),200)
        }
        assert(input.request != nil && input.result.isEmpty && input.failure.isEmpty)
        let stale = input.request!
        model.select(.enZh)
        await input.run(stale) { _ in fatalError("Cannot send a stale request") }
        assert(input.request == nil && input.source == "谢谢。")
        model.select(.zhEn)
        model.translateInput()
        model.homeTab = .practice
        assert(input.request == nil && input.source == "谢谢。")
        model.homeTab = .input
        model.translateInput()
        model.route = .apple(.zhEn)
        await model.languageRefresh?.value
        assert(input.request == nil && input.source == "谢谢。")

        input.source = ""
        let home = NSHostingView(rootView:HomeView(app:model))
        let window = NSWindow(contentRect:NSRect(origin:.zero,size:home.fittingSize),
                              styleMask:.borderless,backing:.buffered,defer:false)
        window.appearance = NSAppearance(named:.aqua)
        window.contentView = home
        _ = try image(home,named:"input-empty")
        assert(home.bounds.size == NSSize(width:824,height:500), "\(home.bounds)")
        func focusedEditor() async throws -> NSTextView {
            for _ in 0..<100 {
                if let text = window.firstResponder as? NSTextView, text.isEditable,
                   text.isDescendant(of:home) { return text }
                try await Task.sleep(for:.milliseconds(10))
            }
            preconditionFailure("Expected focus on input, got \(String(describing:window.firstResponder))")
        }
        _ = try await focusedEditor()
        window.makeFirstResponder(nil)
        await Task.yield()
        model.openInput()
        let editor = try await focusedEditor()
        if #available(macOS 26,*), await TranslationDirection.zhEn.status() == .installed {
            model.languageStatus = { _ in .installed }
            await model.checkLanguages()
            let source = "明天上午十点开会。\n\n请提前准备好会议材料。"
            editor.insertText(source,replacementRange:NSRange(location:0,length:0))
            try await Task.sleep(for:.milliseconds(100))
            assert(input.source == source && input.request == nil && input.result.isEmpty)
            // No keyboard shortcut or button press. Exercise the live editor
            // and Apple session together after the debounce interval.
            for _ in 0..<500 {
                if !input.result.isEmpty || !input.failure.isEmpty { break }
                try await Task.sleep(for:.milliseconds(20))
            }
            let english = input.result
            assert(english.components(separatedBy:"\n\n").count == 2 && english.contains { $0.isASCII && $0.isLetter },
                   "Apple input failed: "+input.failure)
            _ = try image(home,named:"input-english")
            input.copy(to:board)
            assert(board.string(forType:.string) == english)
            print("Apple input:",english)
            window.appearance = NSAppearance(named:.darkAqua)
            _ = try image(home,named:"input-dark")
            let submit = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:0,
                windowNumber:window.windowNumber,context:nil,characters:"\r",charactersIgnoringModifiers:"\r",
                isARepeat:false,keyCode:36)!
            let handled = window.performKeyEquivalent(with:submit)
            assert(handled && input.request != nil)
            input.source = ""
            assert(input.result.isEmpty && input.failure.isEmpty && input.copySucceeded == nil)
        }
        model.route = try TranslationRoute.configured(.chat,direction:.enZh,
            endpoint:"https://translation.example.org/chat",model:"mock",key:"test")
        await model.languageRefresh?.value
        window.appearance = NSAppearance(named:.aqua)
        _ = try image(home,named:"input-external")
        assert(home.fittingSize == home.bounds.size)
        input.source = "Draft"
        model.homeTab = .practice
        await Task.yield()
        home.layoutSubtreeIfNeeded()
        assert(home.fittingSize == home.bounds.size && model.practiceView?.bounds.size == Example.size)
        model.openInput()
        _ = try await focusedEditor()
        assert(input.source == "Draft" && input.request == nil)
        home.layoutSubtreeIfNeeded()
        assert(home.fittingSize == home.bounds.size)
        print("Input checks passed: readiness, direct translation, line breaks, copy, failure and stale requests")
    }

    @MainActor private static func automaticInputChecks() async throws {
        let domain = "test.lenslate.automatic."+UUID().uuidString
        let defaults = UserDefaults(suiteName:domain)!
        defer { defaults.removePersistentDomain(forName:domain) }
        let model = AppModel(defaults:defaults)
        model.languageStatus = { _ in .supported }
        model.route = try .configured(.deepL,direction:.zhEn,key:"test")
        let input = model.input
        input.composing = { true }
        input.source = "你"
        try await Task.sleep(for:.milliseconds(750))
        assert(input.request == nil && input.failure.isEmpty)
        input.composing = { false }
        input.source = "你好"
        try await Task.sleep(for:.milliseconds(350))
        input.source = "你好世界"
        try await Task.sleep(for:.milliseconds(350))
        assert(input.request == nil, "Submitted during typing")
        for _ in 0..<100 where input.request == nil { try await Task.sleep(for:.milliseconds(10)) }
        let job = input.request!
        assert(job.reading.selectionText == "你好世界")
        await input.run(job) { _ in (Data(#"{"translations":[{"text":"Hello world"}]}"#.utf8),200) }
        assert(input.result == "Hello world")

        input.source = "立即翻译"
        model.translateInput()
        await input.run(input.request!) { _ in (Data(#"{"translations":[{"text":"Now"}]}"#.utf8),200) }
        try await Task.sleep(for:.milliseconds(750))
        assert(input.request == nil && input.result == "Now", "Manual submit left a second request queued")
        input.source = "取消"
        input.cancel()
        try await Task.sleep(for:.milliseconds(750))
        assert(input.request == nil)
        input.source = "保密文字"
        model.route = try .configured(.chat,direction:.zhEn,endpoint:"https://example.org/chat",model:"mock",key:"fake")
        try await Task.sleep(for:.milliseconds(750))
        assert(input.request == nil, "Changing services must not forward existing text")
        input.source = "不要发送"
        model.homeTab = .practice
        model.openInput()
        try await Task.sleep(for:.milliseconds(750))
        assert(input.request == nil)
        input.source = "清除"
        input.source = "   \n"
        try await Task.sleep(for:.milliseconds(750))
        assert(input.request == nil && input.failure.isEmpty)
        print("Automatic input passed: composition, debounce, immediate submit, cancellation and engine isolation")
    }
}
