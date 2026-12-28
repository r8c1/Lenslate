// Opt-in, foreground integration test. Use only with generated disposable documents.
// The regular suite never opens other applications or requests system permissions.
import AppKit
import ApplicationServices
import Translation
import QuartzCore

@main @MainActor struct SelectionApps {
    static let samples = [
        "configuration",
        "Keep a local copy of the article.",
        "Choose an article to read.\nThen save it to your reading list.",
        "Save an article before going offline. You can open the local copy later.\nWhen your device is in airplane mode, you can still read the article.\nChoose a larger font if the page is hard to read.",
        "Do not delete the 20 MB file from https://example.com."
    ]
    @MainActor struct Fixture {
        let app: String
        let pid: pid_t
        let token: String
        let text: String
        var application: AXUIElement { AXUIElementCreateApplication(pid) }
        var isCurrent: Bool {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  let window = attribute(application,kAXFocusedWindowAttribute),
                  CFGetTypeID(window) == AXUIElementGetTypeID(),
                  let title = attribute(window as! AXUIElement,kAXTitleAttribute) as? String else { return false }
            return title.contains(token)
        }
        var browser: Bool { app == "Safari" || app == "Google Chrome" }
        var role: String {
            guard isCurrent, let element = attribute(application,kAXFocusedUIElementAttribute),
                  CFGetTypeID(element) == AXUIElementGetTypeID() else { return "unknown" }
            return attribute(element as! AXUIElement,kAXRoleAttribute) as? String ?? "none"
        }
        // Safari may initially keep focus in the address bar. Click inside
        // the generated, noninteractive page only, never in the toolbar.
        func focusDocument() {
            guard browser, isCurrent, let window = attribute(application,kAXFocusedWindowAttribute),
                  CFGetTypeID(window) == AXUIElementGetTypeID() else { return }
            let target = window as! AXUIElement
            var origin = CGPoint.zero, size = CGSize.zero
            guard let position = attribute(target,kAXPositionAttribute),
                  let dimensions = attribute(target,kAXSizeAttribute),
                  AXValueGetValue(position as! AXValue,.cgPoint,&origin),
                  AXValueGetValue(dimensions as! AXValue,.cgSize,&size), size.height > 380 else { return }
            let p = CGPoint(x:origin.x+size.width*0.56,y:origin.y+size.height*0.62)
            var hit:AXUIElement?
            guard AXUIElementCopyElementAtPosition(application,Float(p.x),Float(p.y),&hit) == .success,
                  let hit, let role = attribute(hit,kAXRoleAttribute) as? String,
                  ["AXWebArea","AXGroup","AXStaticText"].contains(role), isCurrent else { return }
            for kind in [CGEventType.leftMouseDown,.leftMouseUp] {
                CGEvent(mouseEventSource:nil,mouseType:kind,mouseCursorPosition:p,mouseButton:.left)?.postToPid(pid)
            }
        }
        @discardableResult func command(_ code:CGKeyCode) -> Bool {
            guard isCurrent, let down = CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:true),
                  let up = CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:false) else { return false }
            down.flags = .maskCommand
            up.flags = .maskCommand
            down.postToPid(pid); up.postToPid(pid)
            return true
        }
    }
    static func attribute(_ target:AXUIElement,_ name:String) -> CFTypeRef? {
        var value:CFTypeRef?
        return AXUIElementCopyAttributeValue(target,name as CFString,&value) == .success ? value : nil
    }
    static func open(app:String,index:Int,folder:URL) async throws -> Fixture {
        let name = "LenslateTest-"+UUID().uuidString.prefix(10)
        let text = samples[index]
        let suffix = app == "TextEdit" ? "txt" : app == "Preview" ? "pdf" : "html"
        let url = folder.appendingPathComponent(name+"."+suffix)
        if suffix == "pdf" {
            var box = CGRect(x:0,y:0,width:740,height:420)
            let context = CGContext(url as CFURL,mediaBox:&box,nil)!
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:false)
            for (i,line) in text.components(separatedBy:"\n").enumerated() {
                (line as NSString).draw(at:CGPoint(x:25,y:360-i*24),withAttributes:[
                    .font:NSFont.systemFont(ofSize:16),.foregroundColor:NSColor.black])
            }
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
            context.closePDF()
        } else {
            let body = suffix == "txt" ? text : """
            <!doctype html><meta charset="utf-8"><title>\(name)</title>
            <body><main id="sample" tabindex="-1" style="font:20px/1.6 system-ui;white-space:pre-wrap">\(text)</main>
            <script>
            function selectSample() {
                const el = document.getElementById('sample');
                el.focus();
                const range = document.createRange();
                range.selectNodeContents(el);
                window.getSelection().removeAllRanges();
                window.getSelection().addRange(range);
            }
            window.addEventListener('load', () => [150,480,780].forEach(ms => setTimeout(selectSample,ms)));
            document.addEventListener('click', () => setTimeout(selectSample,50));
            </script></body>
            """
            try body.write(to:url,atomically:true,encoding:.utf8)
        }
        let folder = ["TextEdit","Preview"].contains(app) ? "/System/Applications/" : "/Applications/"
        let process = try await NSWorkspace.shared.open([url],withApplicationAt:URL(fileURLWithPath:folder+app+".app"),
                                                       configuration:NSWorkspace.OpenConfiguration())
        let fixture = Fixture(app:app,pid:process.processIdentifier,token:String(name),text:text)
        process.activate(options:[])
        for _ in 0..<80 {
            if fixture.isCurrent { break }
            try await Task.sleep(for:.milliseconds(100))
        }
        try await Task.sleep(for:.milliseconds(1150))
        return fixture
    }

    static func normalized(_ text:String) -> String {
        text.split(whereSeparator:\.isWhitespace).joined(separator:" ")
    }

    // Register a temporary test chord only. A generated TextEdit fixture
    // must be active before both the key event and the actual AX read.
    static func benchmark(folder:URL) async throws -> Bool {
        let fixture = try await open(app:"TextEdit",index:1,folder:folder)
        guard fixture.isCurrent, fixture.role == kAXTextAreaRole, fixture.command(0) else { return false }
        defer { if fixture.isCurrent { fixture.command(13) } }
        try await Task.sleep(for:.milliseconds(240))
        let controller = SelectionController(route:.apple(.enZh))
        controller.languagesReady = { true }
        controller.fetch = { pid in
            guard pid == fixture.pid, fixture.isCurrent else { throw SelectionFailure.changed }
            let selected = try await SelectionReader.frontSelection(pid:pid)
            guard normalized(selected.text) == normalized(fixture.text) else { throw SelectionFailure.changed }
            return selected
        }
        var count = 0
        let keys = HotKeys(registerDefaults:false) { action in
            guard action == .selection, fixture.isCurrent else { return }
            count += 1
            controller.start()
        }
        defer { withExtendedLifetime(keys) {}; controller.stop() }
        let key = Shortcut(key:"9",control:true,option:true,shift:true,command:true)
        guard keys.install(key,for:.selection), let code = key.code else { print("Shortcut busy"); return false }
        var elapsed = [Int]()
        for i in 0...30 {
            guard fixture.isCurrent, fixture.role == kAXTextAreaRole,
                  let down = CGEvent(keyboardEventSource:nil,virtualKey:CGKeyCode(code),keyDown:true),
                  let up = CGEvent(keyboardEventSource:nil,virtualKey:CGKeyCode(code),keyDown:false) else { return false }
            down.flags = [.maskCommand,.maskControl,.maskAlternate,.maskShift]
            up.flags = down.flags
            let start = ProcessInfo.processInfo.systemUptime
            down.post(tap:.cghidEventTap)
            up.post(tap:.cghidEventTap)
            for _ in 0..<1500 {
                if controller.current?.phase == .finished { break }
                try await Task.sleep(for:.milliseconds(3))
            }
            guard count == i+1, controller.current?.phase == .finished, let panel = controller.live,
                  panel.isVisible, controller.current?.hasTranslation == true else {
                print("No completed translation",i,count,String(describing:controller.current?.phase))
                return false
            }
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.display()
            CATransaction.flush()
            let time = Int(((ProcessInfo.processInfo.systemUptime-start)*1000).rounded())
            if i > 0 { elapsed.append(time) } else { print("Warm-up",time) }
            controller.stop()
            try await Task.sleep(for:.milliseconds(85))
        }
        print("Hot key to window flush (ms)",elapsed)
        elapsed.sort()
        print("n=30, median",Double(elapsed[14]+elapsed[15])/2,"P95",elapsed[28],"failures 0")
        return true
    }

    static func run() async throws -> Bool {
        guard AXIsProcessTrusted() else { print("No AX access. No documents opened."); return false }
        guard #available(macOS 26,*),
              await LanguageAvailability().status(from:TextLanguage.english.locale,to:TextLanguage.chinese.locale) == .installed
        else { print("Missing Apple offline model."); return false }
        let path = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/selection-fixtures")
        try FileManager.default.createDirectory(at:path,withIntermediateDirectories:true)
        if CommandLine.arguments.contains("--benchmark") { return try await benchmark(folder:path) }
        var all = 0, passed = true
        let smoke = CommandLine.arguments.contains("--smoke")
        for app in ["TextEdit","Safari","Google Chrome","Preview"] {
            if CommandLine.arguments.contains("--browsers"), !["Safari","Google Chrome"].contains(app) { continue }
            var ok = 0
            for i in 0..<(smoke ? 1 : samples.count) {
                let fixture = try await open(app:app,index:i,folder:path)
                if fixture.browser && fixture.role == kAXTextFieldRole {
                    fixture.focusDocument()
                    try await Task.sleep(for:.milliseconds(350))
                }
                if smoke { print(app, "front",fixture.isCurrent,"role",fixture.role) }
                guard fixture.isCurrent, fixture.role != kAXTextFieldRole, fixture.browser || fixture.command(0) else {
                    print(app,i,"SKIP unexpected focus",fixture.role)
                    if fixture.isCurrent { fixture.command(13) }
                    break
                }
                try await Task.sleep(for:.milliseconds(300))
                let role = fixture.role
                let controller = SelectionController(route:.apple(.enZh))
                controller.languagesReady = { true }
                controller.fetch = { pid in
                    guard pid == fixture.pid, fixture.isCurrent else { throw SelectionFailure.changed }
                    let value = try await SelectionReader.frontSelection(pid:pid)
                    guard fixture.isCurrent, normalized(value.text) == normalized(fixture.text) else {
                        throw SelectionFailure.changed
                    }
                    return value
                }
                guard fixture.isCurrent else { throw SelectionFailure.changed }
                controller.start()
                for _ in 0..<500 {
                    guard let phase = controller.current?.phase, phase == .reading || phase == .translating else { break }
                    try await Task.sleep(for:.milliseconds(20))
                }
                let result = controller.current?.result
                let translated = result?.text(for:.target) ?? ""
                controller.live?.displayIfNeeded()
                let meaning: Bool
                switch i {
                case 0: meaning = translated.contains("配置")
                case 1: meaning = translated.contains("本地") && translated.contains("副本")
                case 2: meaning = translated.contains("选择") && translated.contains("保存")
                case 3: meaning = translated.contains("离线") && translated.contains("飞行") && translated.contains("字体")
                default: meaning = translated.contains("不") && translated.contains("20 MB") && translated.contains("https://example.com")
                }
                let success = controller.current?.phase == .finished && controller.live?.isVisible == true &&
                    result?.translations.count == result?.reading.segments.count &&
                    meaning
                print(app,i,role,success ? "PASS" : "FAIL",success ? "" : String(describing:controller.current?.phase),
                      controller.current?.anchor?.rect.isEmpty == false ? "range" : "pointer",
                      success ? translated.replacingOccurrences(of:"\n",with:" ") : "")
                if success { ok += 1 }
                controller.stop()
                try await Task.sleep(for:.milliseconds(120))
                // Close only the disposable document/tab we created.
                if fixture.isCurrent { fixture.command(13) }
                try await Task.sleep(for:.milliseconds(220))
            }
            all += ok
            passed = passed && ok >= (smoke ? 1 : 4)
        }
        print("Selected and translated",all,"of",CommandLine.arguments.contains("--browsers") ? 2 : smoke ? 4 : 20)
        return passed && all >= (CommandLine.arguments.contains("--browsers") ? 2 : smoke ? 4 : 18)
    }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do { exit(try await run() ? 0 : 1) }
            catch { print("Integration error",error); exit(1) }
        }
        app.run()
    }
}
