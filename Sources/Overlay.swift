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

// The diagonal corners mark the start and end of the same gesture in
// the practice page and in the screen overlay. Both use flipped coordinates.
enum CaptureFrame {
    static func draw(_ rect:CGRect, onDark:Bool, hint:Bool = false) {
        let color = NSColor(hex:onDark ? 0x7CE6CC : 0x006D60)
        if hint {
            color.withAlphaComponent(0.06).setFill()
            NSBezierPath(roundedRect:rect,xRadius:4,yRadius:4).fill()
        } else {
            let outline = NSBezierPath(rect:rect)
            NSColor.black.withAlphaComponent(0.4).setStroke()
            outline.lineWidth = 3
            outline.stroke()
            color.setStroke()
            outline.lineWidth = 1
            outline.stroke()
        }
        let length = min(12,rect.width/2,rect.height/2)
        let corners = NSBezierPath()
        corners.move(to:CGPoint(x:rect.minX,y:rect.minY+length))
        corners.line(to:rect.origin)
        corners.line(to:CGPoint(x:rect.minX+length,y:rect.minY))
        corners.move(to:CGPoint(x:rect.maxX-length,y:rect.maxY))
        corners.line(to:CGPoint(x:rect.maxX,y:rect.maxY))
        corners.line(to:CGPoint(x:rect.maxX,y:rect.maxY-length))
        corners.lineJoinStyle = .round
        corners.lineCapStyle = .round
        corners.lineWidth = hint ? 2 : 3
        color.setStroke()
        corners.stroke()
    }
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
    private(set) var handle: ToolbarHandle?
    private var expanded = false
    let review = ReadingReview()
    private var tracking: NSTrackingArea?
    var guidance = "拖动框选文字     ·     Esc 取消"
    var start: CGPoint?
    var selection = CGRect.zero
    var choosing = true { didSet { window?.invalidateCursorRects(for: self); needsDisplay = true } }
    var message: String? { didSet { needsDisplay = true } }
    var paints: [Paint] = [] { didSet { needsDisplay = true } }
    var peeking = false { didSet {
        if peeking { original.hide() }
        bar?.isHidden = (peeking && !pinned) || (handle != nil && !expanded)
        handle?.isHidden = peeking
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
        guard !choosing, !peeking, !review.visible, let result else { original.hide(); return }
        let at = convert(event.locationInWindow,from:nil)
        let relative = CGPoint(x:at.x-selection.minX,y:at.y-selection.minY)
        let value = OriginalPreview.hit(at:relative,paints:paints,reading:result.reading)
        original.show(value,at:at,in:self)
    }
    override func mouseExited(with event:NSEvent) { original.hide() }
    override func viewWillMove(toWindow newWindow:NSWindow?) {
        if newWindow == nil { original.hide(); review.close() }
        super.viewWillMove(toWindow:newWindow)
    }
    override func resignFirstResponder() -> Bool {
        peeking = false
        original.hide()
        return super.resignFirstResponder()
    }
    func installBar() {
        let strip = bar ?? ResultBar(pinned:pinned)
        strip.onClose = { [weak self] in self?.onCancel?() }
        strip.onMode = { [weak self] in self?.onToggle?() }
        strip.onPin = { [weak self] in self?.onPin?() }
        strip.onCopy = { [weak self] kind in self?.result?.copy(kind) ?? false }
        strip.onReview = { [weak self] in
            guard let self, let result = self.result else { return }
            self.original.hide()
            self.review.open(in:self,result:result,paints:self.paints)
        }
        if bar == nil { addSubview(strip); bar = strip }
        if let result {
            strip.update(ReadingReport(result,paints:paints))
            review.refresh(result,paints:paints)
        }
        let size = strip.frame.size
        let x = max(4,min(bounds.width-size.width-4,selection.midX-size.width/2))
        let y = max(4,min(bounds.height-size.height-4,selection.midY-size.height/2))
        let slots = [CGPoint(x:x,y:selection.minY-size.height-8),CGPoint(x:x,y:selection.maxY+8),
                     CGPoint(x:selection.maxX+8,y:y),CGPoint(x:selection.minX-size.width-8,y:y)]
        if let position = pinned ? CGPoint(x:x,y:4) : slots.first(where:{
            bounds.insetBy(dx:4,dy:4).contains(CGRect(origin:$0,size:size))
        }) {
            handle?.removeFromSuperview()
            handle = nil
            strip.setFrameOrigin(position)
            strip.isHidden = peeking && !pinned
            return
        }
        if handle == nil {
            let button = ToolbarHandle(frame:handleFrame())
            button.bezelStyle = .rounded
            button.toolTip = "拖动移动，点按或按 B 展开工具栏"
            button.toggle = { [weak self] in self?.toggleBar() }
            button.moved = { [weak self] in self?.placeFloatingBar() }
            addSubview(button)
            handle = button
            expanded = false
        }
        handle?.title = strip.hasDetails ? "详情" : "•••"
        handle?.isHidden = peeking
        strip.isHidden = !expanded || peeking
        placeFloatingBar()
    }
    // Check the corners and edges against OCR, paints and non-text pixels.
    private func handleFrame() -> CGRect {
        let preferred = CGRect(x:bounds.width-60,y:8,width:52,height:32)
        guard let reading = result?.reading else { return preferred }
        let obstacles = reading.segments.map(\.rect) + reading.otherText + paints.map(\.bounds)
        var fallback: CGRect?
        for x in [preferred.minX,8,bounds.midX-preferred.width/2] {
            for y in [preferred.minY,bounds.height-preferred.height-8,bounds.midY-preferred.height/2] {
                let frame = CGRect(origin:CGPoint(x:x,y:y),size:preferred.size)
                let box = frame.insetBy(dx:-3,dy:-3).intersection(selection)
                if box.isNull { return frame }
                let local = box.offsetBy(dx:-selection.minX,dy:-selection.minY)
                if obstacles.contains(where: { $0.intersects(local) }) { continue }
                if fallback == nil { fallback = frame }
                if let pixels = reading.pixels, !pixels.isBlank(local,around:pixels.background(local)) { continue }
                return frame
            }
        }
        return fallback ?? preferred
    }

    private func placeFloatingBar() {
        guard let handle, let bar else { return }
        let top = handle.frame.minY - bar.frame.height - 4
        bar.setFrameOrigin(CGPoint(x:max(4,min(bounds.width-bar.frame.width-4,handle.frame.midX-bar.frame.width/2)),
                                   y:top >= 4 ? top : handle.frame.maxY+4))
    }
    private func toggleBar() {
        guard handle != nil, !peeking else { return }
        expanded.toggle()
        bar?.isHidden = !expanded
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
        case 11 where !event.isARepeat: toggleBar()
        case 2 where !event.isARepeat: if bar?.hasDetails == true { bar?.onReview?() }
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
            Palette.overlay.setFill()
            bounds.fill()
            snapshot?.draw(in:selection,from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)
        }
        if choosing {
            NSColor.black.withAlphaComponent(0.23).setFill(); bounds.fill()
            if !selection.isEmpty {
                NSColor.clear.setFill(); selection.fill(using: .copy)
                CaptureFrame.draw(selection,onDark:true)
            } else if start == nil {
                if let remembered {
                    let outline = NSBezierPath(rect:remembered)
                    outline.setLineDash([6,4],count:2,phase:0)
                    outline.lineWidth = 2
                    NSColor(hex:0x7CE6CC).setStroke()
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
        Palette.overlay.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 12,yRadius:12).fill()
        text.draw(at: rect.origin.applying(.init(translationX:14,y:8)))
    }
}

// For macOS 15, a session must remain attached to an active SwiftUI view.
struct SessionHost: View {
    let direction: TranslationDirection
    let work: (TranslationSession) async -> Void
    var body: some View {
        Color.clear.translationTask(source:direction.source.locale, target:direction.target.locale) { session in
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
    private var pinnedPanel: PinnedPanel?
    var onPermissionDenied: (() -> Void)?
    var captureImage: (CaptureArea) async throws -> CGImage = { try await $0.capture() }
    var regionDefaults = UserDefaults.standard
    #if CHECKS
    var testFrame: CGRect?
    var testViews: [SelectionView] { panels.compactMap { $0.contentView as? SelectionView } }
    #endif
    var hasPin: Bool { pinnedPanel != nil }
    var onStateChange: (() -> Void)?
    var onRead: (() -> Void)?
    var currentRoute: (() -> TranslationRoute?)?
    var mode: Mode
    var onMode: ((Mode) -> Void)?
    var active: Bool { !panels.isEmpty }
    init(mode: Mode) { self.mode = mode }

    func start(route:TranslationRoute, previewAvailable:Bool = false) {
        if active { stop() }
        let generation = current
        let screens = NSScreen.screens
        let last = SavedRegion.load(from:regionDefaults)
        var preferred: OverlayPanel?
        var underMouse: OverlayPanel?
        for screen in screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let panel = OverlayPanel(screen: screen)
            #if CHECKS
            if let testFrame {
                guard screen.frame.contains(testFrame) else { continue }
                panel.setFrame(testFrame,display:false)
            }
            #endif
            let view = SelectionView(frame: NSRect(origin:.zero,size: panel.frame.size))
            let display = SavedRegion.screenIdentifier(number.uint32Value)
            view.remembered = last?.matching(display:display,size:screen.frame.size)
            if view.remembered != nil { preferred = panel }
            let destination = route.engine == .apple ? "" : "发送识别文字到 \(route.displayName.prefix(45))   ·   "
            view.guidance = "拖动框选   ·   \(route.direction.title)   ·   \(destination)Esc 取消"
            panel.contentView = view
            view.review.route = currentRoute
            view.review.onUpdate = { [weak self,weak view] next in
                guard let self, let view, view === self.activeView else { return }
                self.typesetter = next
                self.show()
            }
            view.onCancel = { [weak self,weak view] in
                guard let self, let view, self.panels.contains(where:{ $0.contentView === view }) else { return }
                self.stop()
            }
            view.onToggle = { [weak self,weak view] in
                guard let self, let view, self.panels.contains(where:{ $0.contentView === view }) else { return }
                self.toggle()
            }
            view.onPin = { [weak self,weak view] in
                guard let self, let view, view === self.activeView else { return }
                self.pin()
            }
            view.onSelected = { [weak self,weak view] rect in
                guard let self, let view, self.current == generation, self.activeView == nil else { return }
                if let latest = self.currentRoute?(), latest.id != route.id { self.stop(); return }
                SavedRegion(display:display,size:screen.frame.size,rect:rect).save(to:self.regionDefaults)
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
        activeView?.review.close()
        for panel in panels { panel.orderOut(nil); panel.contentView = nil }
        panels.removeAll()
        activeView = nil; typesetter = nil; page = PageLayout()
    }

    func activated(pid:pid_t) {
        if pid != getpid(), active { stop() }
    }

    func restorePin() {
        guard let pin = pinnedPanel, let screen = pin.screen ?? NSScreen.main else { return }
        pin.resultView.review.close()
        pin.fit(in:screen.visibleFrame)
    }

    func closePin() {
        pinnedPanel?.resultView.review.close()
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
        panel.resultView.review.route = currentRoute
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
            guard let self, !Task.isCancelled, self.current == id else { return }
            self.current = UUID()
            self.job?.cancel()
            self.redraw?.cancel()
            self.legacyHost?.removeFromSuperview()
            self.legacyHost = nil
            guard self.typesetter != nil else {
                self.fail("处理超时，请缩小选区再试。")
                return
            }
            self.typesetter?.markUnfinished("处理超时，可单独重试本段。")
            self.activeView?.progress(false)
            self.activeView?.message = nil
            self.show()
        }
        job = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(20))
                guard let fetch = self?.captureImage, self?.current == id else { return }
                let image = try await fetch(area)
                guard let self, self.current == id else { return }
                view.snapshot = NSImage(cgImage:image,size:area.rect.size)
                view.progress(true)
                let reading = try await OCR.readInteractive(image, size:area.rect.size,direction:route.direction)
                guard self.current == id else { return }
                self.typesetter = Typesetter(reading:reading,translations:[:],routeID:route.id)
                if #unavailable(macOS 26), route.engine == .apple {
                    let host = NSHostingView(rootView: SessionHost(direction:route.direction) { [weak self] session in
                        await self?.translate(reading, route:route, session:session, id:id)
                    })
                    host.frame = NSRect(x: 0,y: 0,width: 1,height: 1)
                    view.addSubview(host); self.legacyHost = host
                } else {
                    await self.translate(reading, route:route, previewAvailable:previewAvailable, id:id)
                }
            } catch {
                guard let self, self.current == id, !Task.isCancelled else { return }
                if CaptureArea.denied(error) {
                    self.stop()
                    self.onPermissionDenied?()
                } else { self.fail(error.localizedDescription) }
            }
        }
    }

    private func translate(_ reading: Reading, route:TranslationRoute, session:TranslationSession? = nil,
                           previewAvailable:Bool = false, id: UUID) async {
        guard current == id else { return }
        if let latest = currentRoute?(), latest.id != route.id { stop(); return }
        let progress = TranslationProgress()
        var failure: Error?
        do {
            if route.engine != .apple { activeView?.message = "正在用 \(route.engine.rawValue) 翻译…" }
            _ = try await Translator.run(reading, route:route, apple:session,previewAvailable:previewAvailable,
                                         progress:progress,beforeBatch:{ [weak self] in
                guard let self, self.current == id else { throw CancellationError() }
                if let latest = self.currentRoute?(), latest.id != route.id {
                    self.stop()
                    throw CancellationError()
                }
            },onProgress:{ [weak self] _ in
                guard let self, self.current == id else { return }
                self.typesetter = progress.result(reading,route:route)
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
        } catch { failure = error }
        guard current == id else { return }
        redraw?.cancel(); redraw = nil
        timeout?.cancel(); timeout = nil
        activeView?.progress(false)
        activeView?.message = nil
        typesetter = progress.result(reading,route:route,error:failure)
        show()
    }
    private func show(partial: Bool = false) {
        guard let typesetter, let activeView else { return }
        activeView.result = typesetter
        activeView.paints = page.update(typesetter,mode:mode)
        if !partial {
            if activeView.bar == nil && !typesetter.translations.isEmpty { onRead?() }
            activeView.installBar()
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
        var initial = PageLayout()
        let paints = initial.update(result,mode:mode)
        let extra: CGFloat = ReadingReport(result,paints:paints).issues.isEmpty ? 0 : 30
        layout = initial
        let logical = CGSize(width:max(ResultBar.size.width+12,page.width),height:page.height+46+extra)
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
        backgroundColor = Palette.overlay
        contentView = view
        view.bounds = CGRect(origin:.zero,size:logical)
        view.pinned = true
        view.snapshot = image
        view.result = result
        view.choosing = false
        view.selection = CGRect(x:(logical.width-page.width)/2,y:46+extra,width:page.width,height:page.height)
        view.onToggle = { [weak self] in
            guard let self, let current = self.resultView.result else { return }
            self.mode = self.mode.next
            self.render(current)
        }
        view.review.onUpdate = { [weak self] in self?.render($0) }
        render(result)
    }
    private func render(_ result:Typesetter) {
        let view = resultView
        view.result = result
        view.paints = layout.update(result,mode:mode)
        let top: CGFloat = ReadingReport(result,paints:view.paints).issues.isEmpty ? 46 : 76
        if top != view.selection.minY {
            view.selection.origin.y = top
            fit(in:screen?.visibleFrame ?? frame)
        } else { view.installBar() }
    }

    func fit(in screen:CGRect) {
        let view = resultView
        let logical = CGSize(width:max(ResultBar.size.width+12,view.selection.width),height:view.selection.maxY)
        let visible = screen.insetBy(dx:6,dy:6)
        let scale = min(1,visible.width/logical.width,visible.height/logical.height)
        let size = CGSize(width:logical.width*scale,height:logical.height*scale)
        let x = max(visible.minX,min(frame.minX,visible.maxX-size.width))
        let y = max(visible.minY,min(frame.minY,visible.maxY-size.height))
        setFrame(CGRect(x:x,y:y,width:size.width,height:size.height),display:false)
        view.bounds = CGRect(origin:.zero,size:logical)
        view.installBar()
    }
}
