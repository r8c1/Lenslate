import AppKit
import SwiftUI
import Translation

final class OverlayPanel: NSPanel {
    nonisolated static let marker = "InPlace.CaptureOverlay"
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        title = Self.marker
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        acceptsMouseMovedEvents = true
        hidesOnDeactivate = false
        animationBehavior = .none
        isReleasedWhenClosed = false
        isMovable = false
    }
}

func selectionRect(_ a: CGPoint, _ b: CGPoint, in bounds: CGRect) -> CGRect {
    CGRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(b.x-a.x), height: abs(b.y-a.y))
        .integral.intersection(bounds)
}

@MainActor
final class SelectionView: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var onSelected: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?
    var onToggle: (() -> Void)?
    var onPin: (() -> Void)?
    var remembered: CGRect?
    var result: Typesetter?
    var snapshot: NSImage?
    var pinned = false
    let original = OriginalPreview()
    private(set) var bar: ResultBar?
    private var tracking: NSTrackingArea?
    var guidance = "拖动框选英文区域     ·     Esc 取消"
    var start: CGPoint?
    var selection = CGRect.zero
    var choosing = true { didSet { window?.invalidateCursorRects(for: self); needsDisplay = true } }
    var message: String? { didSet { needsDisplay = true } }
    var paints: [Paint] = [] { didSet { needsDisplay = true } }
    var peeking = false { didSet {
        if peeking { original.hide() }
        bar?.isHidden = peeking && !pinned
        needsDisplay = true
    } }
    var activity: NSProgressIndicator?

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: choosing ? .crosshair : .arrow)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let next = NSTrackingArea(rect:.zero,options:[.inVisibleRect,.mouseMoved,.mouseEnteredAndExited,.activeAlways],
                                  owner:self,userInfo:nil)
        addTrackingArea(next)
        tracking = next
    }
    override func mouseMoved(with event:NSEvent) {
        guard !choosing, !peeking, let result else { original.hide(); return }
        let at = convert(event.locationInWindow,from:nil)
        let relative = CGPoint(x:at.x-selection.minX,y:at.y-selection.minY)
        let value = OriginalPreview.hit(at:relative,paints:paints,reading:result.reading)
        original.show(value,at:at,in:self)
    }
    override func mouseExited(with event:NSEvent) { original.hide() }
    override func viewWillMove(toWindow newWindow:NSWindow?) {
        if newWindow == nil { original.hide() }
        super.viewWillMove(toWindow:newWindow)
    }
    override func resignFirstResponder() -> Bool {
        peeking = false
        original.hide()
        return super.resignFirstResponder()
    }
    func installBar() {
        guard bar == nil else { return }
        let strip = ResultBar(pinned:pinned)
        let size = ResultBar.size
        let x = max(4,min(bounds.width-size.width-4,selection.midX-size.width/2))
        let above = selection.minY-8-size.height
        let below = selection.maxY+8
        let y = pinned ? 4 : (above >= 5 ? above : (below+size.height <= bounds.height-5 ? below : 6))
        strip.setFrameOrigin(CGPoint(x:x,y:y))
        strip.onClose = { [weak self] in self?.onCancel?() }
        strip.onMode = { [weak self] in self?.onToggle?() }
        strip.onPin = { [weak self] in self?.onPin?() }
        strip.onCopy = { [weak self] kind in self?.result?.copy(kind) ?? false }
        addSubview(strip)
        strip.isHidden = peeking && !pinned
        bar = strip
    }
    override func mouseDown(with event: NSEvent) {
        if pinned {
            original.hide()
            window?.makeKey()
            window?.makeFirstResponder(self)
            window?.performDrag(with:event)
            return
        }
        guard choosing else { onCancel?(); return }
        window?.makeKey()
        start = convert(event.locationInWindow, from: nil)
        selection = .zero; needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start, choosing else { return }
        selection = selectionRect(start, convert(event.locationInWindow, from: nil), in: bounds)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        guard choosing, start != nil else { return }
        mouseDragged(with: event)
        start = nil
        guard selection.width >= 12 && selection.height >= 8 else { onCancel?(); return }
        choosing = false
        onSelected?(selection)
    }
    override func rightMouseDown(with event: NSEvent) { onCancel?() }
    override func scrollWheel(with event: NSEvent) { if !pinned { onCancel?() } }
    override func magnify(with event: NSEvent) { if !pinned { onCancel?() } }
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        if event.keyCode == 8, event.modifierFlags.contains(.command), let bar {
            bar.copySelection(event.modifierFlags.contains(.option) ? .both :
                                event.modifierFlags.contains(.shift) ? .source : .target)
            return true
        }
        return super.performKeyEquivalent(with:event)
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: onCancel?()
        case 36,76:
            if choosing, start == nil, let remembered, !event.isARepeat {
                selection = remembered
                choosing = false
                onSelected?(remembered)
            }
        case 35 where !event.isARepeat: if bar != nil { onPin?() }
        case 48 where !event.isARepeat: original.hide(); onToggle?()
        case 49: peeking = true
        default: break
        }
    }
    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { peeking = false }
    }
    override func cancelOperation(_ sender: Any?) { onCancel?() }

    func progress(_ show: Bool) {
        activity?.stopAnimation(nil); activity?.removeFromSuperview(); activity = nil
        if show {
            let x = min(bounds.maxX-24,selection.maxX+5)
            let spin = NSProgressIndicator(frame: NSRect(x: x,y: min(bounds.maxY-24,selection.maxY+3),width: 19,height: 19))
            spin.style = .spinning; spin.controlSize = .small
            addSubview(spin); spin.startAnimation(nil); activity = spin
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        // Keep the nearly transparent areas hit-testable, so a dismissal click
        // cannot inadvertently press a control in the application underneath.
        NSColor.black.withAlphaComponent(choosing ? 0 : 0.004).setFill()
        dirtyRect.fill(using: .copy)
        if pinned {
            NSColor(hex:0x17323C).setFill()
            bounds.fill()
            snapshot?.draw(in:selection,from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)
        }
        if choosing {
            NSColor.black.withAlphaComponent(0.23).setFill(); bounds.fill()
            if !selection.isEmpty {
                NSColor.clear.setFill(); selection.fill(using: .copy)
                NSColor.systemMint.setStroke()
                let outline = NSBezierPath(rect: selection.insetBy(dx: -0.75,dy: -0.75))
                outline.lineWidth = 1.5; outline.stroke()
            } else if start == nil {
                if let remembered {
                    let outline = NSBezierPath(rect:remembered)
                    outline.setLineDash([6,4],count:2,phase:0)
                    outline.lineWidth = 2
                    NSColor.systemMint.setStroke()
                    outline.stroke()
                }
                hint(guidance + (remembered == nil ? "" : "    ·    ↩ 翻译上次区域"), y: 57)
            }
        } else if !peeking {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: selection).addClip()
            let t = NSAffineTransform(); t.translateX(by: selection.minX,yBy:selection.minY); t.concat()
            for paint in paints { paint.draw() }
            NSGraphicsContext.restoreGraphicsState()
            if let message {
                let below = max(selection.maxY,bar?.frame.maxY ?? 0)+13
                let y = below <= bounds.height-44 ? below : max(8,selection.minY-48)
                hint(message,y:y)
            }
        }
    }
    func hint(_ s: String, y: CGFloat) {
        let text = NSAttributedString(string: s, attributes: [.foregroundColor: NSColor.white,
            .font: NSFont.systemFont(ofSize: 13,weight:.medium)])
        let size = text.size()
        let x = (selection.isEmpty ? bounds.midX : selection.midX)
        let rect = NSRect(x: max(8,min(bounds.width-size.width-36,x-size.width/2-14)),
                          y: y, width: size.width+28, height: size.height+16)
        NSColor(white:0.085,alpha:0.9).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 11,yRadius:11).fill()
        text.draw(at: rect.origin.applying(.init(translationX:14,y:8)))
    }
}

// For macOS 15, a session must remain attached to an active SwiftUI view.
struct SessionHost: View {
    let work: (TranslationSession) async -> Void
    var body: some View {
        Color.clear.translationTask(source: OfflineTranslation.en, target: OfflineTranslation.zh) { session in
            await work(session)
        }
    }
}

@MainActor
final class CaptureController {
    private var panels = [OverlayPanel]()
    private var job: Task<Void,Never>?
    private var timeout: Task<Void,Never>?
    private var redraw: Task<Void,Never>?
    private var current = UUID()
    private var typesetter: Typesetter?
    private var page = PageLayout()
    private var legacyHost: NSView?
    private weak var activeView: SelectionView?
    private var pinnedPanel: NSPanel?
    var hasPin: Bool { pinnedPanel != nil }
    var onStateChange: (() -> Void)?
    var mode: Mode
    var onMode: ((Mode) -> Void)?
    var active: Bool { !panels.isEmpty }
    init(mode: Mode) { self.mode = mode }

    func start(route:TranslationRoute = .apple, previewAvailable:Bool = false) {
        if active { stop() }
        let screens = NSScreen.screens
        let last = SavedRegion.load()
        var preferred: OverlayPanel?
        var underMouse: OverlayPanel?
        for screen in screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let panel = OverlayPanel(screen: screen)
            let view = SelectionView(frame: NSRect(origin:.zero,size: screen.frame.size))
            let display = SavedRegion.screenIdentifier(number.uint32Value)
            view.remembered = last?.matching(display:display,size:screen.frame.size)
            if view.remembered != nil { preferred = panel }
            if route.engine != .apple {
                view.guidance = "拖动框选英文   ·   发送识别文字到 \(route.displayName.prefix(45))   ·   Esc 取消"
            }
            panel.contentView = view
            view.onCancel = { [weak self] in self?.stop() }
            view.onToggle = { [weak self] in self?.toggle() }
            view.onPin = { [weak self] in self?.pin() }
            view.onSelected = { [weak self,weak view] rect in
                guard let self, let view else { return }
                SavedRegion(display:display,size:screen.frame.size,rect:rect).save()
                self.onStateChange?()
                let area = CaptureArea(displayID: number.uint32Value, rect: rect, scale: screen.backingScaleFactor)
                self.begin(area, on: view, route:route, previewAvailable:previewAvailable)
            }
            panels.append(panel)
            panel.orderFrontRegardless()
            if screen.frame.contains(NSEvent.mouseLocation) { underMouse = panel }
            panel.makeFirstResponder(view)
        }
        (preferred ?? underMouse ?? panels.first)?.makeKey()
    }

    func stop() {
        current = UUID()
        job?.cancel(); job = nil; timeout?.cancel(); timeout = nil
        redraw?.cancel(); redraw = nil
        legacyHost?.removeFromSuperview(); legacyHost = nil
        for panel in panels { panel.orderOut(nil); panel.contentView = nil }
        panels.removeAll()
        activeView = nil; typesetter = nil; page = PageLayout()
    }

    func closePin() {
        pinnedPanel?.orderOut(nil)
        pinnedPanel?.contentView = nil
        pinnedPanel = nil
        onStateChange?()
    }

    private func pin() {
        guard let source = activeView, let image = source.snapshot, let result = source.result,
              let host = source.window, let screen = host.screen else { return }
        let target = host.convertToScreen(source.convert(source.selection,to:nil))
        presentPin(result:result,image:image,target:target,screen:screen,mode:mode)
    }
    func presentPin(result:Typesetter,image:NSImage,target:CGRect,screen:NSScreen,mode:Mode) {
        if hasPin { closePin() }
        let panel = PinnedPanel(result:result,image:image,target:target,screen:screen,mode:mode)
        panel.resultView.onCancel = { [weak self] in self?.closePin() }
        pinnedPanel = panel
        stop()
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(panel.resultView)
        onStateChange?()
    }

    private func begin(_ area: CaptureArea, on view: SelectionView, route:TranslationRoute, previewAvailable:Bool) {
        let id = current
        activeView = view
        for panel in panels where panel !== view.window { panel.orderOut(nil) }
        view.window?.makeKey()
        view.window?.makeFirstResponder(view)
        view.displayIfNeeded()
        // Wait one compositor frame before requesting the image so no marquee is included.
        timeout = Task { [weak self] in
            // Vision can take over a minute to prepare its model on first use.
            try? await Task.sleep(for: .seconds(120))
            guard !Task.isCancelled, self?.current == id else { return }
            self?.job?.cancel()
            self?.redraw?.cancel()
            self?.current = UUID()
            self?.fail("处理超时，请缩小选区再试。")
        }
        job = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(20))
                let image = try await area.capture()
                guard let self, self.current == id else { return }
                view.snapshot = NSImage(cgImage:image,size:area.rect.size)
                view.progress(true)
                let reading = try await OCR.readInteractive(image, size:area.rect.size)
                guard self.current == id else { return }
                if #unavailable(macOS 26), route.engine == .apple {
                    let host = NSHostingView(rootView: SessionHost { [weak self] session in
                        await self?.translate(reading, route:route, session:session, id:id)
                    })
                    host.frame = NSRect(x: 0,y: 0,width: 1,height: 1)
                    view.addSubview(host); self.legacyHost = host
                } else {
                    await self.translate(reading, route:route, previewAvailable:previewAvailable, id:id)
                }
            } catch {
                if self?.current == id { self?.fail(error.localizedDescription) }
            }
        }
    }

    private func translate(_ reading: Reading, route:TranslationRoute, session:TranslationSession? = nil,
                           previewAvailable:Bool = false, id: UUID) async {
        do {
            if route.engine != .apple { activeView?.message = "正在用 \(route.engine.rawValue) 翻译…" }
            let translations = try await Translator.run(reading, route:route, apple:session,
                                                         previewAvailable:previewAvailable, onProgress:{ [weak self] values in
                guard let self, self.current == id else { return }
                self.typesetter = Typesetter(reading: reading, translations: values)
                if self.activeView?.paints.isEmpty == true {
                    self.show(partial: true)
                } else if self.redraw == nil {
                    self.redraw = Task { [weak self] in
                        try? await Task.sleep(for: .milliseconds(55))
                        guard let self, !Task.isCancelled, self.current == id else { return }
                        self.redraw = nil
                        self.show(partial: true)
                    }
                }
            })
            guard current == id else { return }
            redraw?.cancel(); redraw = nil
            typesetter = Typesetter(reading: reading,translations: translations)
            timeout?.cancel(); timeout = nil
            activeView?.progress(false)
            activeView?.message = nil
            show()
        } catch {
            guard current == id else { return }
            redraw?.cancel(); redraw = nil
            if let typesetter, !typesetter.translations.isEmpty {
                timeout?.cancel()
                activeView?.progress(false)
                show()
                activeView?.message = "已保留可用译文。"+Translator.message(error)
            } else { fail(Translator.message(error)) }
        }
    }
    private func show(partial: Bool = false) {
        guard let typesetter, let activeView else { return }
        activeView.result = typesetter
        activeView.paints = page.update(typesetter,mode:mode)
        if !partial {
            activeView.installBar()
            if activeView.paints.isEmpty { activeView.message = "原位空间不足，可以复制译文或按 Esc 退出。" }
        }
    }
    private func toggle() {
        guard typesetter != nil else { return }
        mode = mode.next; onMode?(mode); show(partial:activeView?.activity != nil)
    }
    private func fail(_ text: String) {
        timeout?.cancel()
        activeView?.progress(false)
        activeView?.message = String(text.prefix(68))
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            if !Task.isCancelled { self?.stop() }
        }
    }
}

// Fixed results occupy only their own window. The original full-display
// selection panels are dismissed so other apps remain usable without hooks.
@MainActor
final class PinnedPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    let resultView: SelectionView
    private var layout = PageLayout()
    private var mode: Mode

    init(result:Typesetter,image:NSImage,target:CGRect,screen:NSScreen,mode:Mode) {
        self.mode = mode
        let box = screen.visibleFrame.insetBy(dx:6,dy:6)
        let page = result.reading.size
        let logical = CGSize(width:max(ResultBar.size.width+12,page.width),height:page.height+46)
        let scale = min(1,box.width/logical.width,box.height/logical.height)
        let size = CGSize(width:logical.width*scale,height:logical.height*scale)
        let x = max(box.minX,min(box.maxX-size.width,target.midX-size.width/2))
        let y = max(box.minY,min(box.maxY-size.height,target.minY))
        let view = SelectionView(frame:CGRect(origin:.zero,size:size))
        resultView = view
        super.init(contentRect:CGRect(origin:CGPoint(x:x,y:y),size:size),
                   styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        title = "译镜 · 固定译文"
        level = .floating
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        hasShadow = true
        backgroundColor = NSColor(hex:0x17323C)
        contentView = view
        view.bounds = CGRect(origin:.zero,size:logical)
        view.pinned = true
        view.snapshot = image
        view.result = result
        view.choosing = false
        view.selection = CGRect(x:(logical.width-page.width)/2,y:46,width:page.width,height:page.height)
        view.paints = layout.update(result,mode:mode)
        view.onToggle = { [weak self] in
            guard let self else { return }
            self.mode = self.mode.next
            self.resultView.paints = self.layout.update(result,mode:self.mode)
        }
        view.installBar()
    }
}
