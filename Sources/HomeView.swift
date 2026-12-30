import SwiftUI
import Translation

struct HomeView: View {
    @ObservedObject var app: AppModel
    @LocalState private var showingAccess = false

    var body: some View {
        VStack(spacing:12) {
            header.frame(height:36)
            Group {
                if app.homeTab == .input {
                    InputTranslationView(app:app,input:app.input)
                } else {
                    VStack(spacing:0) {
                        practiceToolbar
                        PracticeSheet(app:app)
                            .frame(width:Example.size.width,height:Example.size.height)
                        practiceFooter
                    }
                }
            }
            // Keep the window stable while switching tasks, including during a download.
            .frame(width:Example.size.width,height:Example.size.height + 44 + 40)
            .clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
            .paperPanel(radius:16)
            shortcuts.frame(height:32)
        }
        .padding(.horizontal,28).padding(.top,28).padding(.bottom,12)
        .frame(width:Example.size.width + 56)
        .foregroundStyle(Palette.ink)
        .tint(Palette.accent)
        .background(Palette.background)
        .sheet(isPresented:$app.editingEngine) { EngineSettings(app:app) }
        .sheet(isPresented:$app.editingShortcut) { ShortcutSettings(app:app) }
        .onChange(of:app.inputFocusID) { showingAccess = false }
        .translationTask(app.configuration) { session in await app.download(session) }
    }

    private var header: some View {
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.6.1"
        return HStack(spacing:16) {
            HStack(spacing:8) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:32,height:32)
                    .accessibilityHidden(true)
                Text("译镜").font(.system(size:17,weight:.semibold))
            }
            .fixedSize().help("译镜 v\(version) · 关闭窗口后可从菜单栏打开")
            Divider().frame(height:16)
            HStack(spacing:4) {
                ForEach(AppModel.HomeTab.allCases,id:\.self) { tab in
                    let selected = app.homeTab == tab
                    Button {
                        if tab == .input { app.openInput() } else { app.homeTab = tab }
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size:14,weight:selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Palette.accent : Palette.secondary)
                    }
                    .buttonStyle(LensButton(.quiet))
                    .background {
                        if selected { TabSelection() }
                    }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.fixedSize().accessibilityElement(children:.contain).accessibilityLabel("首页")
            Spacer(minLength:0)
            if !app.engineWarning.isEmpty {
                Button("引擎配置未载入") { app.editingEngine = true }
                    .buttonStyle(LensButton(.quiet)).disabled(app.downloading).help(app.engineWarning)
            }
            engineStatus
            Button { app.editingEngine = true } label: {
                HStack(spacing:8) {
                    Image(systemName:app.route.engine.icon).font(.system(size:16))
                    Text(app.route.engine.rawValue)
                    Image(systemName:"chevron.down").imageScale(.small).foregroundStyle(Palette.muted)
                }
            }
            .buttonStyle(LensButton(.quiet)).disabled(app.downloading).fixedSize()
            .help(app.route.engine == .apple && app.languagesReady ? "离线语言包已就绪 · 切换翻译引擎" : "切换翻译引擎")
        }
    }

    @ViewBuilder private var engineStatus: some View {
        if app.route.engine != .apple {
            let host = app.route.url?.host ?? app.route.displayName
            let action = app.homeTab == .input ? "停顿后自动发送至 " : "练习和框选会将文字发送至 "
            Text(verbatim:action + host)
                .font(.system(size:12)).foregroundStyle(Palette.secondary)
                .lineLimit(1).truncationMode(.middle)
                .help(action + (app.route.url?.absoluteString ?? host) + "，截图保留在本机。")
        } else if app.downloading || app.availability[app.direction] == .supported {
            Button(app.downloading ? "准备中…" : "下载语言包") { app.prepare() }
                .buttonStyle(LensButton(.primary)).disabled(app.downloading)
                .help("下载 \(app.direction.title) 所需的离线语言包")
        } else if app.availability[app.direction] == nil {
            ProgressView().controlSize(.small).accessibilityLabel("正在检查语言包")
        } else if app.unsupported {
            Text("此方向暂不支持").font(.system(size:12)).foregroundStyle(Palette.warning)
                .help(AppModel.unsupportedHint)
        }
    }

    private var practiceToolbar: some View {
        HStack(spacing:12) {
            HStack(spacing:0) {
                LanguageMenu(app:app,source:true)
                SwapLanguages(app:app)
                LanguageMenu(app:app,source:false)
            }
            Spacer(minLength:0)
            if app.practicing {
                Menu("操作") {
                    if let report = app.practiceReport, !report.issues.isEmpty {
                        Button("查看详情或重试") { app.practiceView?.openReview() }
                        Text(report.copyScope)
                    }
                    Button("固定译文") { app.pinPractice?() }
                    Divider()
                    ForEach(CopyKind.allCases,id:\.self) { kind in
                        Button("复制"+kind.rawValue) { app.practiceView?.copyReading(kind) }
                            .disabled(kind == .target && app.practiceReport?.translated == 0)
                    }
                }.menuStyle(.borderlessButton).fixedSize().disabled(app.livePractice && app.practiceReport == nil)
                Button("还原") { app.practicing = false }.buttonStyle(LensButton(.quiet,compact:true))
            }
            if app.direction.hasDetailedExamples {
                Menu {
                    Picker("练习样例",selection:$app.example) {
                        ForEach([Example.sky,.web,.settings]) { example in
                            Text(example.rawValue).tag(example)
                        }
                    }.pickerStyle(.inline)
                } label: {
                    Text("样例 · "+app.example.rawValue)
                }
                .menuStyle(.borderlessButton).fixedSize().help("切换练习样例")
            }
            Picker("显示模式",selection:$app.mode) {
                ForEach(Mode.allCases,id:\.self) { mode in Text(mode.rawValue).tag(mode) }
            }.pickerStyle(.segmented).labelsHidden().fixedSize()
        }
        .padding(.horizontal,16).frame(height:44)
        .overlay(alignment:.bottom) { Rectangle().fill(Palette.rule).frame(height:1) }
    }

    private var practiceFooter: some View {
        HStack(spacing:12) {
            Image(systemName:"cursorarrow.and.square.on.square.dashed")
                .font(.system(size:16)).accessibilityHidden(true)
            Text(practiceHint).lineLimit(1).monospacedDigit()
                .help(app.practicing ? practiceHint : "练习时选中整段，翻译其他应用时只识别框内文字。")
            if let report = app.practiceReport, !report.issues.isEmpty {
                Button("查看详情") { app.practiceView?.openReview() }
                    .buttonStyle(LensButton(.secondary,compact:true)).fixedSize()
            }
            Spacer(minLength:0)
            if app.practicing {
                hint("Tab","切换模式")
                hint("空格","按住看原文")
                hint("Esc","还原")
            }
        }
        .font(.system(size:12)).foregroundStyle(Palette.secondary)
        .padding(.horizontal,24).frame(height:40)
        .overlay(alignment:.top) { Rectangle().fill(Palette.rule).frame(height:1) }
    }

    private var practiceHint: String {
        if !app.practiceStatus.isEmpty { return app.practiceStatus }
        if app.practicing && !app.livePractice { return "预置译文 · 将指针移到译文上查看原文" }
        return app.livePractice ? "拖选原文，松开查看整段译文" : "拖选原文，松开查看预置译文"
    }

    private func hint(_ key:String, _ label:String) -> some View {
        HStack(spacing:4) {
            Keycaps(keys:key)
            Text(label)
        }.fixedSize()
    }

    private var noticeTitle: String? {
        switch app.notice {
        case "", AppModel.unsupportedHint: return nil // Already shown next to the engine.
        case AppModel.permissionHint: return "需允许录屏"
        case AppModel.languageHint, AppModel.downloadHint: return "语言包未就绪"
        case ReaderError.unsupportedOCR.localizedDescription: return "此语言不可框选"
        default: return "查看提示"
        }
    }

    private var shortcuts: some View {
        HStack(spacing:16) {
            ViewThatFits(in:.horizontal) {
                shortcutButtons(compact:false)
                shortcutButtons(compact:true)
            }
            Spacer(minLength:0)
            if let noticeTitle {
                Button { showingAccess = true } label: {
                    Label(noticeTitle,systemImage:"exclamationmark.triangle")
                        .font(.system(size:12)).foregroundStyle(Palette.warning)
                }.buttonStyle(.plain).accessibilityLabel(app.notice).help(app.notice)
            }
            Button { showingAccess = true } label: {
                HStack(spacing:8) {
                    Image(systemName:"slider.horizontal.3").font(.system(size:16))
                    Text("权限设置")
                }
            }
            .buttonStyle(LensButton(.quiet)).fixedSize()
            .help("查看权限和刷新状态")
            .popover(isPresented:$showingAccess,arrowEdge:.top) {
                AccessSettings(app:app)
            }
        }
    }

    private func shortcutButtons(compact:Bool) -> some View {
        HStack(spacing:compact ? 8 : 16) {
            shortcut(.input,keys:app.inputShortcut,icon:"keyboard",compact:compact)
            shortcut(.capture,keys:app.shortcut,icon:"viewfinder",compact:compact)
            shortcut(.selection,keys:app.selectionShortcut,icon:"text.cursor",compact:compact)
        }.fixedSize()
    }

    private func shortcut(_ action:ShortcutAction, keys:String, icon:String, compact:Bool) -> some View {
        let canStart = action == .capture && app.ready
        let help = action == .input ? "打开输入翻译并聚焦原文框" :
            (canStart ? "框选其他应用中的文字" : "查看"+action.title+"翻译的使用方法和权限")
        return HStack(spacing:0) {
            Button {
                if action == .input { app.openInput() }
                else if canStart { app.capture?() }
                else { showingAccess = true }
            } label: {
                HStack(spacing:8) {
                    if !compact {
                        Image(systemName:icon).font(.system(size:16)).frame(width:16)
                    }
                    Text(canStart ? "开始框选" : action.title+"翻译")
                }
            }
            .buttonStyle(LensButton(.quiet)).help(help)
            Button { app.showShortcut(action) } label: {
                if keys.isEmpty {
                    Text("设置快捷键").font(.system(size:12)).foregroundStyle(Palette.accent)
                } else {
                    Keycaps(keys:compact ? keys.replacingOccurrences(of:" ",with:"") : keys)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("修改"+action.settingsTitle).accessibilityValue(keys)
            .help("修改"+action.settingsTitle)
        }.fixedSize()
    }
}

// Echo the two corners of the selection hint on the active task.
private struct TabSelection: View {
    var body: some View {
        RoundedRectangle(cornerRadius:6).fill(Palette.accent.opacity(0.06))
            .overlay {
                GeometryReader { proxy in
                    let w = proxy.size.width, h = proxy.size.height
                    Path { path in
                        path.move(to:CGPoint(x:0,y:8))
                        path.addLine(to:.zero)
                        path.addLine(to:CGPoint(x:8,y:0))
                        path.move(to:CGPoint(x:w-8,y:h))
                        path.addLine(to:CGPoint(x:w,y:h))
                        path.addLine(to:CGPoint(x:w,y:h-8))
                    }
                    .stroke(Palette.accent,style:StrokeStyle(lineWidth:1.5,lineCap:.round,lineJoin:.round))
                }
            }
    }
}

struct AccessSettings: View {
    @ObservedObject var app: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("权限设置").font(.system(size:16,weight:.semibold))
                Spacer()
                Button { app.refresh() } label: {
                    Label("刷新状态",systemImage:"arrow.clockwise")
                }.buttonStyle(LensButton(.quiet,compact:true))
            }
            row(.capture,details:captureDetails) {
                if app.hasPermission {
                    ready("已允许录屏")
                } else {
                    Button("允许录屏") { dismiss(); app.permission() }
                        .buttonStyle(LensButton(.secondary,compact:true)).disabled(!app.canRecognize)
                }
            }
            Divider()
            row(.selection,details:selectionDetails) {
                if app.accessibilityReady {
                    ready("已允许辅助功能")
                } else {
                    Button("设置辅助功能") { dismiss(); app.explainSelection?() }
                        .buttonStyle(LensButton(.secondary,compact:true))
                }
            }
            Divider()
            if !app.notice.isEmpty {
                Text(app.notice).foregroundStyle(Palette.warning).fixedSize(horizontal:false,vertical:true)
            }
            Text("输入翻译和框选练习无需以上权限。").foregroundStyle(Palette.muted)
        }
        .padding(20).frame(width:408).font(.system(size:12))
        .foregroundStyle(Palette.ink).tint(Palette.accent).background(Palette.background)
        .onExitCommand { dismiss() }
    }

    private var captureDetails: String {
        if !app.canRecognize { return ReaderError.unsupportedOCR.localizedDescription }
        if app.shortcut.isEmpty { return "快捷键不可用，请重新设置或从菜单栏框选。" }
        if !app.hasPermission { return "允许录屏后，即可框选屏幕上的文字。" }
        if !app.textReady { return "请先检查当前方向的离线语言包。" }
        return app.canRepeat ? "按快捷键框选，按回车复用上次选区。" : "按快捷键框选图片或文稿中的文字。"
    }

    private var selectionDetails: String {
        if app.selectionShortcut.isEmpty { return "快捷键不可用，请重新设置或从菜单栏划词。" }
        if !app.accessibilityReady { return "允许辅助功能后，即可读取选中文字。" }
        if !app.textReady { return "请先检查当前方向的离线语言包。" }
        return "在其他应用选中文字，再按快捷键。"
    }

    private func row<Actions:View>(_ action:ShortcutAction, details:String,
                                   @ViewBuilder actions:() -> Actions) -> some View {
        HStack(spacing:16) {
            VStack(alignment:.leading,spacing:4) {
                Text(action.title+"翻译").font(.system(size:14,weight:.medium))
                Text(details).foregroundStyle(Palette.secondary).lineSpacing(4)
                    .fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
            actions().fixedSize()
        }
    }

    private func ready(_ title:String) -> some View {
        Label(title,systemImage:"checkmark.circle").foregroundStyle(Palette.secondary)
    }
}
