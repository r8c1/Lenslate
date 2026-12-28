import AppKit
import ScreenCaptureKit
import QuartzCore

// Exercise the real selection, capture, OCR, translation and drawing callbacks.
// The test explicitly restricts ScreenCaptureKit to its own generated window.
@MainActor enum CaptureChecks {
    static func run() async throws {
        guard CGPreflightScreenCaptureAccess(), let screen = NSScreen.main else {
            print("No recording permission. No request was made."); throw ReaderError.displayGone
        }
        let texts = ["Save a local copy of the article.","Open the file in the editor.",
                     "Choose a larger font.","Check the page number.","Do not remove the original."]
        let origin = screen.visibleFrame
        let frame = CGRect(x:origin.midX-290,y:origin.midY-161,width:580,height:322)
        let fixture = NSWindow(contentRect:frame,styleMask:.borderless,backing:.buffered,defer:false)
        fixture.isReleasedWhenClosed = false
        fixture.backgroundColor = .white
        fixture.hasShadow = false
        fixture.title = "Lenslate · 0.5.1 test fixture"
        let labels = texts.enumerated().map { i,text -> NSTextField in
            let label = NSTextField(labelWithString:text)
            label.textColor = .black
            label.font = .systemFont(ofSize:18)
            label.frame = CGRect(x:18,y:frame.height-40-62*CGFloat(i),width:538,height:26)
            fixture.contentView!.addSubview(label)
            return label
        }
        fixture.orderFrontRegardless()
        fixture.display()
        let defaultsID = "test.lenslate.capture."+UUID().uuidString
        let controller = CaptureController(mode:.bilingual)
        controller.regionDefaults = UserDefaults(suiteName:defaultsID)!
        controller.testFrame = frame
        controller.captureImage = { area in
            let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
            guard let target = content.windows.first(where:{
                $0.windowID == CGWindowID(fixture.windowNumber) && $0.owningApplication?.processID == getpid()
            }) else { throw ReaderError.displayGone }
            return try await area.capture(using:SCContentFilter(desktopIndependentWindow:target))
        }
        defer {
            controller.stop()
            controller.closePin()
            controller.regionDefaults.removePersistentDomain(forName:defaultsID)
            fixture.orderOut(nil)
        }
        try await Task.sleep(for:.milliseconds(220))
        var times = [Double](), failures = 0, samples = "sample\tlines\tmilliseconds\tstatus\n"
        for i in 0...31 {
            let lines = i == 0 || i == 31 ? 1 : 1+(i-1)%5
            // Production preheats Vision at launch. Exercise the fast fallback
            // once, then await the preheat before measuring regular captures.
            if i == 1 { await OCR.prepare() }
            if i == 31 {
                labels[0].stringValue = "Preferences"
                fixture.display()
                try await Task.sleep(for:.milliseconds(80))
            }
            controller.start(route:.apple(.enZh))
            guard let view = controller.testViews.first, let host = view.window else { throw ReaderError.displayGone }
            func event(_ kind:NSEvent.EventType, _ x:CGFloat, _ y:CGFloat) -> NSEvent {
                NSEvent.mouseEvent(with:kind,location:CGPoint(x:x,y:frame.height-y),modifierFlags:[],
                    timestamp:0,windowNumber:host.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            }
            view.mouseDown(with:event(.leftMouseDown,0,0))
            let release = event(.leftMouseUp,frame.width,CGFloat(lines*62))
            let before = ProcessInfo.processInfo.systemUptime
            view.mouseUp(with:release)
            while view.paints.isEmpty && controller.active && view.bar == nil &&
                    ProcessInfo.processInfo.systemUptime-before < (i == 0 ? 120 : 8) {
                try await Task.sleep(for:.milliseconds(4))
            }
            view.displayIfNeeded()
            host.display()
            CATransaction.flush()
            let elapsed = (ProcessInfo.processInfo.systemUptime-before)*1000
            let matches = view.result?.text(for:.source) == labels.prefix(lines).map(\.stringValue).joined(separator:"\n\n")
            let chinese = view.paints.contains { paint in
                paint.runs.last?.value.string.range(of:#"\p{Han}"#, options:.regularExpression) != nil
            }
            let success = matches && chinese && host.isVisible
            if !success { print("Unexpected capture",view.result?.text(for:.source) ?? "no text") }
            let kind = i == 0 ? "cold" : i == 31 ? "local" : "warm"
            let status = success ? kind : "failed-"+kind
            samples += "\(i)\t\(lines)\t\(Int(elapsed.rounded()))\t\(status)\n"
            print("Capture",i,lines,Int(elapsed.rounded()),status)
            if !success { failures += 1 }
            else if kind == "warm" { times.append(elapsed) }
            controller.stop()
            try await Task.sleep(for:.milliseconds(55))
        }
        try samples.write(to:ScreenChecks.folder.appendingPathComponent("latency.tsv"),atomically:true,encoding:.utf8)
        if times.count == 30 {
            times.sort()
            print("Warm n=30 median",Int(((times[14]+times[15])/2).rounded()),"P95",Int(times[28].rounded()),"failures",failures)
        }

        // Verify both visible results and interrupted in-flight requests with a pin present.
        let pinReading = Reading(direction:.enZh,size:CGSize(width:360,height:65),segments:[
            Paragraph(lines:[TextLine(text:"A local copy.",rect:CGRect(x:8,y:4,width:120,height:18))])
        ],otherText:[],pixels:nil)
        controller.presentPin(result:Typesetter(reading:pinReading,translations:[0:"本地副本。"]),
                              image:NSImage(size:pinReading.size),target:frame,screen:screen,mode:.bilingual)
        var captures = 0, denied = false
        controller.onPermissionDenied = { denied = true }
        let key = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,
                                   context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:53)!
        let scroll = NSEvent(cgEvent:CGEvent(scrollWheelEvent2Source:nil,units:.line,wheelCount:1,
                                             wheel1:2,wheel2:0,wheel3:0)!)!
        for i in 0..<40 {
            if i == 20 {
                controller.captureImage = { _ in
                    captures += 1
                    throw NSError(domain:SCStreamErrorDomain,code:SCStreamError.Code.userDeclined.rawValue)
                }
            }
            controller.start(route:.apple(.enZh))
            let view = controller.testViews[0]
            let panel = view.window!
            view.choosing = false
            view.selection = CGRect(x:0,y:0,width:frame.width,height:62)
            view.onSelected?(view.selection)
            if i < 20 {
                for _ in 0..<500 where view.paints.isEmpty {
                    try await Task.sleep(for:.milliseconds(8))
                }
                guard !view.paints.isEmpty, panel.isVisible else { throw ReaderError.translation }
                panel.display()
            }
            switch i%4 {
            case 0: view.keyDown(with:key)
            case 1:
                controller.start(route:.apple(.enZh))
                view.onSelected?(view.bounds)
                view.onCancel?()
                guard controller.active, controller.testViews.first !== view else { throw ReaderError.displayGone }
                controller.stop()
            case 2: view.scrollWheel(with:scroll)
            default: controller.activated(pid:getpid()+1)
            }
            guard !controller.active, !panel.isVisible, panel.contentView == nil, controller.hasPin else {
                throw ReaderError.displayGone
            }
            try await Task.sleep(for:.milliseconds(30))
        }
        guard captures == 0 else { throw ReaderError.displayGone }
        controller.start(route:.apple(.enZh))
        controller.currentRoute = { try! TranslationRoute.configured(.deepL,direction:.enZh,key:"mock",preview:false) }
        controller.testViews[0].onSelected?(frame)
        guard !controller.active, captures == 0, controller.hasPin else { throw ReaderError.displayGone }
        controller.currentRoute = nil
        controller.start(route:.apple(.enZh))
        let last = controller.testViews[0]
        last.onSelected?(last.bounds)
        try await Task.sleep(for:.milliseconds(120))
        guard denied, !controller.active, captures == 1, controller.hasPin else { throw ReaderError.displayGone }
        print("Exit checks 20/20 after drawing + 20/20 before capture: Escape, reselect, scroll, activation. Pin preserved. Denial returned to setup.")
        guard failures == 0, times.count == 30, (times[14]+times[15])/2 <= 1500 else { throw ReaderError.translation }
    }
}
