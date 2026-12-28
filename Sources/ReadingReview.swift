import SwiftUI
import Translation

// Derive placement from the current mode's actual paints. An unplaced
// translation is still available for copying, and must never be re-requested.
struct ReadingReport {
    struct Entry: Identifiable {
        let id: Int
        let source: String
        let translation: String?
        let draft: Bool
        let verbatim: Bool
        let drawn: Bool
        let failure: String?
        var needsRetry: Bool { !verbatim && (translation == nil || draft) }
        var hidden: Bool { translation != nil && !drawn }
        var status: String {
            if verbatim {
                return ProtectedText.isCode(source) ? "代码或命令 · 保留原文" : "链接、路径或参数等 · 保留原文"
            }
            if draft { return hidden ? "初译 · 未原位显示" : "初译 · 终译未完成" }
            return hidden ? "已译 · 未原位显示" : "未译 · 保留原文"
        }
    }

    let entries: [Entry]
    var issues: [Entry] { entries.filter { $0.verbatim || $0.hidden || $0.needsRetry } }
    var total: Int { entries.filter { !$0.verbatim }.count }
    var translated: Int { entries.filter { $0.translation != nil }.count }
    var shown: Int { entries.filter(\.drawn).count }
    var drafts: Int { entries.filter(\.draft).count }
    var preserved: Int { entries.count - total }
    var summary: String {
        var parts = [String]()
        if total > 0 {
            parts.append("已译 \(translated)/\(total) 段")
            if translated > shown { parts.append("原位显示 \(shown) 段") }
            if drafts > 0 { parts.append("初译 \(drafts) 段") }
        }
        if preserved > 0 { parts.append("保留原文 \(preserved) 段") }
        return parts.joined(separator:" · ")
    }
    var copyScope: String {
        "复制译文只含已有译文（\(translated) 段\(drafts > 0 ? "，含 \(drafts) 段初译" : "")）。原文和双语包含保留的原句、链接与代码。"
    }

    init(_ result:Typesetter, paints:[Paint]) {
        let drawn = Set(paints.map(\.segmentID))
        entries = result.reading.columns.flatMap { $0 }.map { id in
            Entry(id:id,source:result.reading.segments[id].text,translation:result.translations[id],
                  draft:result.draftIDs.contains(id),verbatim:result.reading.verbatim.contains(id),
                  drawn:drawn.contains(id),failure:result.failures[id])
        }
    }
}

extension TranslationProgress {
    func result(_ reading:Reading, route:TranslationRoute, error:Error? = nil) -> Typesetter {
        var value = Typesetter(reading:reading,translations:output,draftIDs:draftIDs,routeID:route.id)
        for id in invalid { value.failures[id] = ReaderError.alteredLiteral.localizedDescription }
        if let error {
            value.markUnfinished(Translator.message(error))
        }
        return value
    }
}

extension Typesetter {
    mutating func markUnfinished(_ message:String) {
        for id in reading.segments.indices where !reading.verbatim.contains(id) && failures[id] == nil &&
            (translations[id] == nil || draftIDs.contains(id)) {
            failures[id] = message
        }
    }

    @MainActor func retry(_ id:Int, route:TranslationRoute, session:TranslationSession? = nil,
                          transport:@escaping TranslationAPI.Transport = TranslationAPI.send) async throws -> Typesetter {
        guard reading.segments.indices.contains(id), !reading.verbatim.contains(id),
              translations[id] == nil || draftIDs.contains(id), route.id == routeID else { return self }
        let single = Reading(direction:reading.direction,size:reading.size,segments:[reading.segments[id]],otherText:[],pixels:nil)
        var next = self
        do {
            let values = try await Translator.run(single,route:route,apple:session,transport:transport)
            guard let text = values[0] else { throw ReaderError.translation }
            next.translations[id] = text
            next.draftIDs.remove(id)
            next.failures[id] = nil
        } catch {
            if error is CancellationError { throw error }
            if case ReaderError.alteredLiteral = error {
                next.translations[id] = nil
                next.draftIDs.remove(id)
            }
            next.failures[id] = Translator.message(error)
        }
        try Task.checkCancellation()
        return next
    }
}

struct ReviewContent: View {
    let report: ReadingReport
    let busy: Int?
    let routeName: String?
    let retry: (Int) -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(report.summary).font(.system(size:14,weight:.semibold)).monospacedDigit().lineLimit(2)
                Spacer()
                Button("关闭",action:close).buttonStyle(LensButton(.quiet,compact:true)).keyboardShortcut(.cancelAction)
            }
            Divider()
            ScrollView {
                LazyVStack(alignment:.leading,spacing:12) {
                    ForEach(report.issues) { entry in
                        VStack(alignment:.leading,spacing:8) {
                            HStack {
                                Text(entry.status).font(.system(size:12,weight:.medium))
                                    .foregroundStyle(entry.needsRetry ? Palette.warning : Palette.secondary)
                                Spacer()
                                if entry.needsRetry, routeName != nil {
                                    Button(busy == entry.id ? "重试中…" : "重试本段") { retry(entry.id) }
                                        .buttonStyle(LensButton(.secondary,compact:true)).disabled(busy != nil)
                                }
                            }
                            Text(verbatim:entry.source).font(.system(size:14)).lineSpacing(4).foregroundStyle(Palette.secondary)
                            if let text = entry.translation {
                                Text(verbatim:text).font(.system(size:16,weight:.medium)).lineSpacing(4)
                            }
                            if let reason = entry.failure {
                                Text(reason).font(.system(size:13)).foregroundStyle(Palette.secondary)
                            }
                        }.fixedSize(horizontal:false,vertical:true)
                        Divider()
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,8)
            }
            Divider()
            if report.issues.contains(where:\.needsRetry) {
                Text(routeName.map { "重试只将该段交给 \($0) 翻译。" } ?? "引擎配置已变更，请重新框选。")
                    .font(.callout)
            }
            Text(report.copyScope).font(.system(size:12)).lineSpacing(4).foregroundStyle(Palette.muted).fixedSize(horizontal:false,vertical:true)
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
            .foregroundStyle(Palette.ink).tint(Palette.accent).background(Palette.paper)
    }
}

private final class ReviewPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var dismiss: (() -> Void)?
    override func cancelOperation(_ sender:Any?) { dismiss?() }
    override func keyDown(with event:NSEvent) {
        if event.keyCode == 53 { dismiss?() } else { super.keyDown(with:event) }
    }
}

// Owned by the source view. Never retain the original route (or its key)
// after pinning a result. Re-check the route before every explicit retry.
@MainActor final class ReadingReview {
    var route: (() -> TranslationRoute?)?
    var onUpdate: ((Typesetter) -> Void)?
    private var panel: ReviewPanel?
    private var work: Task<Void,Never>?
    private var legacyHost: NSView?
    private var busy: Int?
    private var generation = UUID()
    var visible: Bool { panel != nil }

    func open(in view:NSView, result:Typesetter, paints:[Paint]) {
        guard let host = view.window, let screen = host.screen else { return }
        if visible { close(); return }
        guard !ReadingReport(result,paints:paints).issues.isEmpty else { return }
        let space = screen.visibleFrame.insetBy(dx:8,dy:8)
        let w = min(space.width,480), h = min(space.height,368)
        let anchor = host.convertToScreen(view.convert(view.bounds,to:nil))
        let box = CGRect(x:max(space.minX,min(space.maxX-w,anchor.midX-w/2)),
                         y:max(space.minY,min(space.maxY-h,anchor.midY-h/2)),width:w,height:h)
        let p = ReviewPanel(contentRect:box,styleMask:[.nonactivatingPanel,.titled,.fullSizeContentView],
                            backing:.buffered,defer:false)
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.isMovableByWindowBackground = true
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        p.hidesOnDeactivate = false
        p.level = NSWindow.Level(rawValue:host.level.rawValue+1)
        p.dismiss = { [weak self] in self?.close() }
        panel = p
        refresh(result,paints:paints)
        host.addChildWindow(p,ordered:.above)
        p.makeKeyAndOrderFront(nil)
    }

    func refresh(_ result:Typesetter, paints:[Paint]) {
        guard let panel else { return }
        let report = ReadingReport(result,paints:paints)
        guard !report.issues.isEmpty else { close(); return }
        let current = route?()
        let name = current?.id == result.routeID ? current?.displayName : nil
        let root = ReviewContent(report:report,busy:busy,routeName:name,retry:{ [weak self] id in
            self?.retry(id,result:result,paints:paints)
        },close:{ [weak self] in self?.close() })
        if let v = panel.contentView as? NSHostingView<ReviewContent> { v.rootView = root }
        else {
            let v = NSHostingView(rootView:root)
            v.sizingOptions = []
            panel.contentView = v
        }
    }

    private func retry(_ id:Int, result:Typesetter, paints:[Paint]) {
        guard busy == nil, let route = route?(), route.id == result.routeID else {
            refresh(result,paints:paints); return
        }
        busy = id
        refresh(result,paints:paints)
        let token = generation
        let run: @MainActor (TranslationSession?) async -> Void = { [weak self] session in
            let next = try? await result.retry(id,route:route,session:session)
            guard let self, self.generation == token else { return }
            self.busy = nil
            self.legacyHost?.removeFromSuperview()
            self.legacyHost = nil
            guard let next, !Task.isCancelled, self.route?()?.id == route.id else {
                self.refresh(result,paints:paints)
                return
            }
            self.onUpdate?(next)
        }
        if #unavailable(macOS 26), route.engine == .apple {
            let host = NSHostingView(rootView:SessionHost(direction:route.direction) { session in await run(session) })
            host.frame = CGRect(x:0,y:0,width:1,height:1)
            panel?.contentView?.addSubview(host)
            legacyHost = host
        } else {
            work = Task { await run(nil) }
        }
    }

    func close() {
        generation = UUID()
        work?.cancel(); work = nil; busy = nil
        legacyHost?.removeFromSuperview(); legacyHost = nil
        if let p = panel {
            p.parent?.removeChildWindow(p)
            p.orderOut(nil)
            p.contentView = nil
            panel = nil
        }
    }
}
