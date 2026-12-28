import AppKit
import SwiftUI
import Translation
import ApplicationServices

enum SelectionPhase: Equatable {
    case reading, confirm, translating, finished, problem(SelectionFailure), failed(String)
}

enum SelectionCommand {
    case confirm, close, pin, expand, settings, capture, home
}

// A pinned result retains the translated paragraphs and the public destination,
// never the route, credentials, AX object or a screenshot.
@MainActor final class SelectionCard: ObservableObject {
    let pid: pid_t
    let routeID: UUID
    let direction: TranslationDirection
    let engine: Engine
    let destination: String
    let mouse: CGPoint
    var anchor: SelectionAnchor?
    @Published var phase = SelectionPhase.reading
    @Published var result: Typesetter?
    @Published var expanded = false
    @Published var pinned = false
    @Published var copied: CopyKind?
    var command: ((SelectionCommand) -> Void)?
    private var feedback: Task<Void,Never>?

    init(pid:pid_t,route:TranslationRoute,mouse:CGPoint) {
        self.pid = pid
        routeID = route.id
        direction = route.direction
        engine = route.engine
        self.mouse = mouse
        destination = route.url?.absoluteString ?? route.displayName
    }

    var long: Bool {
        guard let result else { return false }
        return result.reading.segments.count > 1 || (result.reading.selectionText?.count ?? 0) > 110 ||
            result.translations.values.contains { $0.count > 90 }
    }
    var hasTranslation: Bool { result?.translations.isEmpty == false }
    var canCopy: Bool {
        if case .failed = phase { return true }
        return phase == .finished
    }
    func copy(_ kind:CopyKind, to board:NSPasteboard = .general) {
        guard canCopy, let result, kind != .target || hasTranslation, result.copy(kind,to:board) else { return }
        copied = kind
        feedback?.cancel()
        feedback = Task { [weak self] in
            try? await Task.sleep(for:.seconds(1.2))
            if !Task.isCancelled { self?.copied = nil }
        }
    }
}

@MainActor final class SelectionController {
    var route: () -> TranslationRoute
    var frontmost: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    var trusted: () -> Bool = { AXIsProcessTrusted() }
    var fetch: (pid_t) async throws -> SelectedText = { try await SelectionReader.frontSelection(pid:$0) }
    var transport: TranslationAPI.Transport = TranslationAPI.send
    var languagesReady: () -> Bool = { false }
    var languageStatus: (TranslationDirection) async -> LanguageAvailability.Status = { await $0.status() }
    var onAccessChange: ((Bool) -> Void)?
    var onCapture: (() -> Void)?
    var onHome: (() -> Void)?
    var onPinChanged: (() -> Void)?
    private(set) var current: SelectionCard?
    private(set) var live: SelectionPanel?
    private(set) var pinned: SelectionPanel?
    private var work: Task<Void,Never>?
    private var timeout: Task<Void,Never>?
    private let visible: Bool

    init(visible:Bool = true, route:TranslationRoute = .apple(.zhEn)) {
        self.visible = visible
        self.route = { route }
    }

    private func checkAccess(_ card:SelectionCard) -> Bool {
        let allowed = trusted()
        onAccessChange?(allowed)
        if !allowed {
            card.result = nil
            finish(card,.problem(.permission))
        }
        return allowed
    }

    func start() {
        stop()
        let card = SelectionCard(pid:frontmost() ?? 0,route:route(),mouse:NSEvent.mouseLocation)
        current = card
        card.command = { [weak self,weak card] command in
            if let card { self?.perform(command,for:card) }
        }
        guard checkAccess(card) else { return }
        guard card.pid > 0, card.pid != getpid() else { finish(card,.problem(.unsupported)); return }
        armTimeout(card,seconds:5)
        work = Task { [weak self] in
            guard let self else { return }
            do {
                let selection = try await self.fetch(card.pid)
                guard self.current === card, !Task.isCancelled else { return }
                guard self.frontmost() == card.pid else { throw SelectionFailure.changed }
                guard self.checkAccess(card) else { return }
                guard !selection.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
                    throw SelectionFailure.empty
                }
                self.timeout?.cancel()
                card.anchor = self.anchor(card,bounds:selection.bounds)
                let reading = Reading(direction:card.direction,selectedText:selection.text)
                card.result = Typesetter(reading:reading,translations:[:],routeID:card.routeID)
                if reading.verbatim.count == reading.segments.count {
                    self.finish(card,.finished)
                } else if card.engine == .apple {
                    self.translate(card)
                } else {
                    self.finish(card,.confirm)
                }
            } catch {
                guard !Task.isCancelled, self.current === card else { return }
                if self.frontmost() != card.pid { self.stop(); return }
                if error as? SelectionFailure == .permission { self.onAccessChange?(false) }
                self.finish(card,.problem(error as? SelectionFailure ?? .unsupported))
            }
        }
    }

    func stop() {
        current = nil
        work?.cancel(); work = nil
        timeout?.cancel(); timeout = nil
        live?.dismiss()
        live = nil
    }

    func closePin() {
        pinned?.dismiss()
        pinned = nil
        onPinChanged?()
    }

    func environmentChanged() {
        guard let current else { return }
        if frontmost() != current.pid || route().id != current.routeID { stop() }
    }

    private func perform(_ command:SelectionCommand, for card:SelectionCard) {
        if pinned?.card === card {
            switch command {
            case .close: closePin()
            case .expand: card.expanded.toggle(); pinned?.resize()
            default: break
            }
            return
        }
        guard current === card else { return }
        switch command {
        case .close: stop()
        case .expand: card.expanded.toggle(); live?.resize()
        case .pin:
            guard card.canCopy, let panel = live else { return }
            closePin()
            panel.removeSession()
            card.pinned = true
            pinned = panel
            live = nil
            stop()
            onPinChanged?()
        case .confirm:
            guard card.phase == .confirm, card.engine != .apple else { return }
            translate(card)
        case .settings:
            guard card.phase == .problem(.permission) else { return }
            stop()
            // Only the explicit settings button can bring up the system prompt.
            // The SDK imports kAXTrustedCheckOptionPrompt as mutable global state.
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
            if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        case .home:
            stop()
            onHome?()
        case .capture:
            guard case .problem(let reason) = card.phase, reason.offersCapture else { return }
            stop()
            onCapture?()
        }
    }

    private func translate(_ card:SelectionCard) {
        guard current === card, let reading = card.result?.reading else { return }
        let selectedRoute = route()
        guard selectedRoute.id == card.routeID, frontmost() == card.pid else { stop(); return }
        guard checkAccess(card) else { return }
        guard selectedRoute.engine == .apple || card.phase == .confirm else { return }
        card.phase = .translating
        render(card)
        armTimeout(card,seconds:120)
        work = Task { [weak self] in
            guard let self, self.current === card else { return }
            if card.engine == .apple {
                // The user can remove a pack in System Settings while the menu bar app is idle.
                let status = await self.languageStatus(card.direction)
                guard self.current === card, !Task.isCancelled else { return }
                guard self.route().id == card.routeID, self.frontmost() == card.pid else { self.stop(); return }
                guard status == .installed else { self.finish(card,.problem(.language)); return }
            }
            if #unavailable(macOS 26), card.engine == .apple {
                self.live?.attachSession { [weak self] session in
                    await self?.run(card,reading:reading,route:selectedRoute,session:session)
                }
            } else {
                await self.run(card,reading:reading,route:selectedRoute,session:nil)
            }
        }
    }

    private func run(_ card:SelectionCard,reading:Reading,route:TranslationRoute,session:TranslationSession?) async {
        guard current === card, !Task.isCancelled else { return }
        guard frontmost() == card.pid, self.route().id == route.id else { stop(); return }
        guard checkAccess(card) else { return }
        let progress = TranslationProgress()
        var failure: Error?
        do {
            _ = try await Translator.run(reading,route:route,apple:session,previewAvailable:languagesReady(),
                                         transport:transport,progress:progress,beforeBatch:{ [weak self] in
                guard let self, self.current === card, self.frontmost() == card.pid,
                      self.route().id == card.routeID else { throw SelectionFailure.changed }
                guard self.trusted() else { throw SelectionFailure.permission }
            },onProgress:{ [weak self] _ in
                guard let self, self.current === card, !Task.isCancelled else { return }
                card.result = progress.result(reading,route:route)
                self.live?.resize()
            })
        } catch { failure = error }
        guard current === card, !Task.isCancelled else { return }
        guard self.route().id == route.id, frontmost() == card.pid else { stop(); return }
        if let reason = failure as? SelectionFailure {
            if reason == .permission {
                onAccessChange?(false)
                card.result = nil
                finish(card,.problem(reason))
            } else { stop() }
            return
        }
        guard checkAccess(card) else { return }
        card.result = progress.result(reading,route:route,error:failure)
        if let failure { finish(card,.failed(Translator.message(failure))) }
        else { finish(card,.finished) }
    }

    private func armTimeout(_ card:SelectionCard,seconds:Int) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(for:.seconds(seconds))
            guard let self, !Task.isCancelled, self.current === card else { return }
            self.work?.cancel()
            self.live?.removeSession()
            if card.phase == .reading { self.finish(card,.problem(.timeout)) }
            else { self.finish(card,.failed(SelectionFailure.timeout.message)) }
        }
    }
    private func anchor(_ card:SelectionCard,bounds:CGRect?) -> SelectionAnchor {
        let screens = NSScreen.screens
        return SelectionAnchor(bounds:bounds,mouse:card.mouse,primaryTop:screens.first?.frame.maxY ?? 0,
                               screens:screens.map(\.visibleFrame))
    }
    private func finish(_ card:SelectionCard,_ phase:SelectionPhase) {
        guard current === card else { return }
        timeout?.cancel(); timeout = nil
        work = nil
        card.phase = phase
        render(card)
    }
    private func render(_ card:SelectionCard) {
        guard current === card else { return }
        if card.anchor == nil { card.anchor = anchor(card,bounds:nil) }
        if live == nil {
            live = SelectionPanel(card:card)
            live?.otherPanel = pinned
        }
        live?.resize()
        if visible { live?.makeKeyAndOrderFront(nil) }
    }
}
