import AppKit
import SwiftUI
import Carbon.HIToolbox
import Translation

@MainActor
final class AppModel: ObservableObject {
    @Published var mode = Mode(rawValue:UserDefaults.standard.string(forKey:"mode") ?? "") ?? .bilingual {
        didSet { UserDefaults.standard.set(mode.rawValue,forKey:"mode"); changed?() }
    }
    @Published var hasPermission = false
    @Published var accessibilityReady = false
    var explainSelection: (() -> Void)?
    @Published var languagesReady = false
    @Published var editingEngine = false
    @Published var route = TranslationRoute.apple {
        didSet { practicing = false; notice = ""; changed?() }
    }
    @Published var downloading = false
    @Published var configuration: TranslationSession.Configuration?
    @Published var notice = ""
    @Published var practiceStatus = ""
    @Published var practiceReport: ReadingReport?
    @Published var canRepeat = SavedRegion.load() != nil
    weak var practiceView: PracticeView?
    var pinPractice: (() -> Void)?
    @Published var practicing = false {
        didSet { if !practicing { practiceStatus = ""; practiceReport = nil } }
    }
    var livePractice: Bool {
        if route.engine != .apple { return true }
        if #available(macOS 26,*) { return languagesReady }
        return false
    }
    @Published var example = Example.sky {
        didSet { practicing = false }
    }
    @Published var shortcut = Shortcut.load().display
    @Published var selectionShortcut = Shortcut.load(.selection).display
    @Published var shortcutAction = ShortcutAction.capture
    @Published var draftShortcut = Shortcut.standard
    @Published var editingShortcut = false
    @Published var shortcutError = ""
    var changeShortcut: ((ShortcutAction,Shortcut) -> Void)?
    func showShortcut(_ action:ShortcutAction = .capture) {
        guard !editingEngine else { return }
        shortcutAction = action
        draftShortcut = Shortcut.load(action)
        shortcutError = ""
        editingShortcut = true
    }
    var changed: (() -> Void)?
    var capture: (() -> Void)?
    private var permissionRequested = false
    private var refreshID = UUID()
    var onRefresh: (() -> Void)?
    var screenAccess: () -> Bool = { CGPreflightScreenCaptureAccess() }
    var selectionAccess: () -> Bool = { AXIsProcessTrusted() }
    var languageStatus: () async -> LanguageAvailability.Status = {
        await LanguageAvailability().status(from:OfflineTranslation.en,to:OfflineTranslation.zh)
    }
    static let permissionHint = "请在「隐私与安全性 → 录屏与系统录音」允许译镜，返回后重试。若仍无效，请退出后重开。"
    static let languageHint = "请先下载英中语言包，也可切换翻译引擎。"
    static let unsupportedHint = "当前系统未提供英中翻译。"
    static let downloadHint = "语言包尚未就绪。可重试，或在「系统设置 → 通用 → 语言与地区」下载。"
    var ready: Bool { hasPermission && (route.engine != .apple || languagesReady) }
    func flip() { mode = mode.next }

    func refreshAccess() {
        accessibilityReady = selectionAccess()
        hasPermission = screenAccess()
        if hasPermission && notice == Self.permissionHint { notice = "" }
    }
    func refresh() {
        refreshAccess()
        onRefresh?()
        let token = UUID()
        refreshID = token
        Task {
            let status = await languageStatus()
            guard refreshID == token else { return }
            languagesReady = status == .installed
            if languagesReady && [Self.languageHint, Self.unsupportedHint, Self.downloadHint].contains(notice) { notice = "" }
            if status == .unsupported && route.engine == .apple && notice.isEmpty {
                notice = Self.unsupportedHint
            }
        }
    }
    func captureBlocked() {
        hasPermission = false
        permissionRequested = true
        notice = Self.permissionHint
    }
    func permission() {
        if !permissionRequested {
            permissionRequested = true
            _ = CGRequestScreenCaptureAccess()
        } else if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        refresh()
        if !hasPermission { notice = Self.permissionHint }
    }
    func prepare() {
        guard !downloading else { return }
        downloading = true; notice = ""
        configuration = OfflineTranslation.configuration
    }
    func download(_ session:TranslationSession) async {
        do {
            try await session.prepareTranslation()
            notice = ""
        } catch {
            notice = Self.downloadHint
        }
        downloading = false
        configuration = nil
        refresh()
    }
}

@MainActor
final class Application: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = AppModel()
    private let bar = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
    private var window: NSWindow!
    private var hotKeys: HotKeys?
    private let updates = UpdateMenu()
    private lazy var capture = CaptureController(mode:model.mode)
    private var pendingCapture: Task<Void,Never>?
    private var pendingID = UUID()
    private let selection = SelectionController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        bar.button?.image = Brand.menuIcon
        bar.button?.toolTip = "译镜 · 划词与框选翻译"
        selection.route = { [weak self] in self?.model.route ?? .apple }
        selection.languagesReady = { [weak self] in self?.model.languagesReady == true }
        selection.onAccessChange = { [weak self] allowed in self?.model.accessibilityReady = allowed }
        model.onRefresh = { [weak self] in self?.restoreShortcuts() }
        capture.onPermissionDenied = { [weak self] in
            guard let self else { return }
            self.showHome()
            self.model.captureBlocked()
        }
        model.explainSelection = { [weak self] in
            guard let self else { return }
            self.model.accessibilityReady = AXIsProcessTrusted()
            if !self.model.accessibilityReady { self.selection.start() }
        }
        selection.onHome = { [weak self] in self?.showHome() }
        selection.onCapture = { [weak self] in self?.begin(hideHome:false) }
        selection.onPinChanged = { [weak self] in self?.makeMenu() }
        model.changed = { [weak self] in self?.selection.environmentChanged(); self?.makeMenu() }
        model.capture = { [weak self] in self?.begin(hideHome:true) }
        capture.currentRoute = { [weak self] in self?.model.route }
        model.pinPractice = { [weak self] in
            guard let self, !self.model.livePractice || self.model.practiceReport != nil,
                  let view = self.model.practiceView, let result = view.readingResult,
                  let window = view.window, let screen = window.screen else { return }
            view.original.hide()
            view.review.close()
            let target = window.convertToScreen(view.convert(view.bounds,to:nil))
            let image = NSImage(cgImage:view.sampleImage(),size:Example.size)
            self.capture.presentPin(result:result,image:image,target:target,screen:screen,mode:view.mode)
        }
        capture.onMode = { [weak self] mode in self?.model.mode = mode }
        capture.onStateChange = { [weak self] in self?.makeMenu() }
        capture.onRead = { [weak self] in self?.model.canRepeat = SavedRegion.load() != nil }
        model.changeShortcut = { [weak self] action,shortcut in
            guard let self else { return }
            guard self.hotKeys?.install(shortcut,for:action) == true else {
                self.model.shortcutError = "无法注册这个组合，可能已被占用。原设置已保留。"
                return
            }
            shortcut.save(action)
            self.syncShortcuts()
            self.restoreShortcuts()
            self.model.editingShortcut = false
            self.model.notice = ""
            self.makeMenu()
        }
        hotKeys = HotKeys { [weak self] action in
            switch action {
            case .capture: self?.begin(hideHome:false)
            case .selection: self?.translateSelection()
            }
        }
        syncShortcuts()
        makeMenu()
        let host = NSHostingView(rootView: HomeView(app:model))
        window = NSWindow(contentRect:NSRect(origin:.zero,size:host.fittingSize),
                          styleMask:[.titled,.closable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.title = "译镜"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = Palette.window
        window.contentView = host
        window.center()
        window.delegate = self
        window.acceptsMouseMovedEvents = true
        NotificationCenter.default.addObserver(self,selector:#selector(changedScreen),
                 name:NSApplication.didChangeScreenParametersNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(changedApp),
                 name:NSWorkspace.didActivateApplicationNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(changedScreen),
                 name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(didWake),
                 name:NSWorkspace.didWakeNotification,object:nil)
        showHome()
        updates.start()
        Task(priority: .utility) { await OCR.prepare() }
    }

    // The main window is a regular Mac app. The status item remains available
    // even when the home window has been closed for menu-bar-only use.
    private func installMainMenu() {
        let main = NSMenu()
        let app = NSMenu(title:"译镜")
        updates.addItems(to:app)
        app.addItem(withTitle:"隐藏译镜",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(.separator())
        app.addItem(withTitle:"退出译镜",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        main.addItem(withTitle:"译镜",action:nil,keyEquivalent:"").submenu = app
        let edit = NSMenu(title:"编辑")
        edit.addItem(withTitle:"剪切",action:#selector(NSText.cut(_:)),keyEquivalent:"x")
        edit.addItem(withTitle:"拷贝",action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        edit.addItem(withTitle:"粘贴",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        edit.addItem(withTitle:"全选",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        main.addItem(withTitle:"编辑",action:nil,keyEquivalent:"").submenu = edit
        let windows = NSMenu(title:"窗口")
        windows.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        main.addItem(withTitle:"窗口",action:nil,keyEquivalent:"").submenu = windows
        NSApp.mainMenu = main
    }

    private func restoreShortcuts() {
        guard let hotKeys else { return }
        var changed = false
        for action in ShortcutAction.allCases where hotKeys.bindings.keys[action] == nil {
            if hotKeys.install(.load(action),for:action) { changed = true }
        }
        if changed { syncShortcuts(); makeMenu() }
    }

    private func syncShortcuts() {
        model.shortcut = hotKeys?.bindings.keys[.capture]?.display ?? ""
        model.selectionShortcut = hotKeys?.bindings.keys[.selection]?.display ?? ""
    }

    func makeMenu() {
        let menu = NSMenu()
        func item(_ title:String,_ action:Selector,_ key:String = "") -> NSMenuItem {
            let entry = NSMenuItem(title:title,action:action,keyEquivalent:key)
            entry.target = self; menu.addItem(entry); return entry
        }
        _ = item("打开译镜",#selector(showHome))
        _ = item("框选翻译      "+model.shortcut,#selector(menuCapture))
        _ = item("划词翻译      "+model.selectionShortcut,#selector(translateSelection))
        _ = item("自定义框选快捷键…",#selector(editShortcut))
        _ = item("自定义划词快捷键…",#selector(editSelectionShortcut))
        if SavedRegion.load() != nil {
            _ = item("忘记上次选区",#selector(forgetRegion))
        }
        if selection.pinned != nil { _ = item("关闭固定划词",#selector(closeSelectionPin)) }
        if capture.hasPin { _ = item("关闭固定译文",#selector(closePin)) }
        menu.addItem(.separator())
        for mode in Mode.allCases {
            let entry = item(mode.rawValue,#selector(setMode(_:)))
            entry.state = model.mode == mode ? .on : .off
        }
        menu.addItem(.separator())
        _ = item("翻译引擎 · "+model.route.engine.rawValue+"…",#selector(showEngines))
        if model.route.engine != .apple {
            _ = item("切回 Apple 离线",#selector(useApple))
        }
        if #available(macOS 26.4,*), model.route.engine == .apple {
            let strategy = item("优先使用高质量翻译",#selector(toggleStrategy))
            strategy.state = UserDefaults.standard.bool(forKey:"fluent") ? .on : .off
            strategy.toolTip = "启用 Apple 智能时使用高质量模型，速度可能较慢。不可用时系统自动采用标准模型。"
        }
        menu.addItem(.separator())
        updates.addItems(to:menu)
        _ = item("退出译镜",#selector(quit),"q")
        bar.menu = menu
    }
    @objc func setMode(_ sender:NSMenuItem) {
        if let mode = Mode(rawValue:sender.title) { model.mode = mode }
    }
    @objc func translateSelection() {
        guard !model.editingEngine, !model.editingShortcut else { return }
        cancelPendingCapture()
        if capture.active { capture.stop() }
        selection.start()
    }
    @objc func closeSelectionPin() { selection.closePin() }
    @objc func menuCapture() { begin(hideHome:false) }
    @objc func showEngines() { showHome(); if !model.editingShortcut { model.editingEngine = true } }
    @objc func editShortcut() { showHome(); model.showShortcut() }
    @objc func editSelectionShortcut() { showHome(); model.showShortcut(.selection) }
    @objc func closePin() { capture.closePin() }
    @objc func forgetRegion() {
        capture.stop()
        UserDefaults.standard.removeObject(forKey:SavedRegion.key)
        model.canRepeat = false
        makeMenu()
    }
    @objc func useApple() {
        capture.stop()
        model.editingEngine = false
        model.route = .apple
        model.refresh()
    }
    @objc func toggleStrategy() {
        let defaults = UserDefaults.standard
        defaults.set(!defaults.bool(forKey:"fluent"),forKey:"fluent")
        makeMenu()
    }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func changedScreen() {
        cancelPendingCapture()
        selection.stop()
        if capture.active { capture.stop() }
        selection.pinned?.resize()
        capture.restorePin()
    }
    @objc func didWake() {
        changedScreen()
        model.refresh()
    }
    func applicationDidBecomeActive(_ notification:Notification) { model.refresh() }
    @objc func changedApp(_ event:Notification) {
        selection.environmentChanged()
        if let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            capture.activated(pid:app.processIdentifier)
        }
    }
    @objc func showHome() {
        cancelPendingCapture()
        selection.stop()
        if capture.active { capture.stop() }
        model.refresh()
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps:true)
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        if window != nil { showHome() }
        return true
    }
    func windowDidBecomeKey(_ notification:Notification) { model.refresh() }
    func windowDidResignKey(_ notification:Notification) { model.practiceView?.original.hide() }
    func windowWillClose(_ notification:Notification) {
        if notification.object as? NSWindow === window {
            model.practiceView?.review.close()
            NSApp.setActivationPolicy(.accessory)
        }
    }
    private func cancelPendingCapture() {
        pendingID = UUID()
        pendingCapture?.cancel()
        pendingCapture = nil
    }

    func begin(hideHome:Bool) {
        selection.stop()
        if pendingCapture != nil { cancelPendingCapture(); return }
        if capture.active { capture.stop(); return }
        guard !model.editingEngine, !model.editingShortcut else { return }
        let id = UUID()
        pendingID = id
        let routeID = model.route.id
        let owner = NSWorkspace.shared.frontmostApplication?.processIdentifier
        pendingCapture = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            defer { if self.pendingID == id { self.pendingCapture = nil } }
            self.model.refreshAccess()
            if self.model.route.engine == .apple && !self.model.languagesReady {
                let status = await self.model.languageStatus()
                guard !Task.isCancelled else { return }
                self.model.languagesReady = status == .installed
            }
            guard self.model.route.id == routeID,
                  owner == NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
            guard self.model.ready else {
                self.model.notice = self.model.hasPermission ? AppModel.languageHint : AppModel.permissionHint
                self.showHome(); return
            }
            if hideHome {
                self.window.orderOut(nil)
                NSApp.setActivationPolicy(.accessory)
                try? await Task.sleep(for:.milliseconds(110))
            }
            guard !Task.isCancelled, !self.model.editingEngine, !self.model.editingShortcut,
                  self.model.route.id == routeID else { return }
            self.capture.mode = self.model.mode
            self.capture.start(route:self.model.route,previewAvailable:self.model.languagesReady)
        }
    }
}

#if !CHECKS
@main
struct Launcher {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = Application()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
