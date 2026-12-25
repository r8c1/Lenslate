import SwiftUI
import Translation

struct HomeView: View {
    @ObservedObject var app: AppModel

    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            header.padding(.bottom,16)
            practiceToolbar.padding(.bottom,8)
            VStack(spacing:0) {
                PracticeSheet(app:app)
                    .frame(width:Example.size.width,height:Example.size.height)
                practiceFooter
            }
            .clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
            .paperPanel(radius:16)
            .padding(.bottom,8)

            translationRow(.capture,details:captureDetails) {
                if app.ready {
                    Button("开始框选") { app.capture?() }.buttonStyle(LensButton(.primary))
                } else {
                    if app.hasPermission {
                        ready("已允许录屏")
                    } else {
                        Button("允许录屏") { app.permission() }
                            .buttonStyle(LensButton(app.route.engine == .apple && !app.languagesReady ? .secondary : .primary))
                    }
                    if app.route.engine == .apple {
                        if app.languagesReady {
                            ready("语言包就绪")
                        } else {
                            Button(app.downloading ? "准备中…" : "下载语言包") { app.prepare() }
                                .buttonStyle(LensButton(.primary)).disabled(app.downloading)
                        }
                    }
                }
            }
            Divider().padding(.leading,32)
            translationRow(.selection,details:selectionDetails) {
                if app.accessibilityReady {
                    ready("已允许辅助功能")
                } else {
                    Button("设置辅助功能") { app.explainSelection?() }.buttonStyle(LensButton())
                }
            }
            Divider()
            statusBar.padding(.top,8)
        }
        .padding(.horizontal,28).padding(.top,28).padding(.bottom,12)
        .frame(width:Example.size.width + 56)
        .foregroundStyle(Palette.ink)
        .tint(Palette.accent)
        .background(Palette.background)
        .sheet(isPresented:$app.editingEngine) { EngineSettings(app:app) }
        .sheet(isPresented:$app.editingShortcut) { ShortcutSettings(app:app) }
        .translationTask(app.configuration) { session in await app.download(session) }
    }

    private var header: some View {
        HStack(spacing:12) {
            HStack(spacing:8) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:40,height:40)
                    .accessibilityHidden(true)
                Text("译镜").font(.system(size:20,weight:.semibold))
                Text("v" + (Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.5.3"))
                    .font(.system(size:12)).monospacedDigit().foregroundStyle(Palette.muted)
            }
            Spacer()
            LanguagePair()
            Divider().frame(height:16)
            Button { app.editingEngine = true } label: {
                HStack(spacing:8) {
                    Image(systemName:app.route.engine.icon)
                    Text(app.route.engine.rawValue)
                    Image(systemName:"chevron.down").imageScale(.small).foregroundStyle(Palette.muted)
                }
            }.buttonStyle(LensButton()).help("切换翻译引擎")
        }
    }

    private var practiceToolbar: some View {
        HStack(spacing:12) {
            Text("框选练习").font(.system(size:16,weight:.semibold))
            Divider().frame(height:16)
            HStack(spacing:4) {
                ForEach([Example.sky, .web, .settings]) { example in
                    let selected = app.example == example
                    Button {
                        if !selected { app.example = example }
                    } label: {
                        Text(example.rawValue)
                            .foregroundStyle(selected ? Palette.accent : Palette.secondary)
                            .overlay(alignment:.bottom) {
                                if selected {
                                    RoundedRectangle(cornerRadius:1).fill(Palette.accent)
                                        .frame(height:2).offset(y:6)
                                }
                            }
                    }
                    .buttonStyle(LensButton(.quiet,compact:true))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.accessibilityElement(children:.contain).accessibilityLabel("练习样例")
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
                }.fixedSize().disabled(app.livePractice && app.practiceReport == nil)
                Button("还原") { app.practicing = false }.buttonStyle(LensButton(.quiet,compact:true))
            }
            Picker("显示模式",selection:$app.mode) {
                ForEach(Mode.allCases,id:\.self) { mode in Text(mode.rawValue).tag(mode) }
            }.pickerStyle(.segmented).labelsHidden().frame(width:164)
        }.frame(height:32)
    }

    private var practiceFooter: some View {
        HStack(spacing:12) {
            Image(systemName:"cursorarrow.and.square.on.square.dashed")
                .font(.system(size:16)).foregroundStyle(Palette.accent).accessibilityHidden(true)
            Text(practiceHint).lineLimit(1).monospacedDigit()
                .help(app.practicing ? practiceHint : "练习时选中整段，翻译其他应用时只识别框内文字。")
            if let report = app.practiceReport, !report.issues.isEmpty {
                Button("查看详情") { app.practiceView?.openReview() }
                    .buttonStyle(LensButton(.secondary,compact:true)).fixedSize()
            }
            Spacer(minLength:0)
            hint("Tab","切换模式")
            hint("空格","按住看原文")
            hint("Esc","还原")
        }
        .font(.system(size:12)).foregroundStyle(Palette.secondary)
        .padding(.horizontal,20).frame(height:44)
        .background { Rectangle().fill(Palette.ink.opacity(0.025)) }
        .overlay(alignment:.top) { Divider() }
    }

    private var practiceHint: String {
        if !app.practiceStatus.isEmpty { return app.practiceStatus }
        if app.practicing && !app.livePractice { return "预置译文 · 将指针移到译文上查看原文" }
        return app.livePractice ? "拖选英文，松开查看整段译文" : "拖选英文，松开查看预置译文"
    }

    private func hint(_ key:String, _ label:String) -> some View {
        HStack(spacing:4) {
            Keycaps(keys:key)
            Text(label)
        }.fixedSize()
    }

    private var captureDetails: String {
        if app.shortcut.isEmpty { return "快捷键不可用，请重新设置或从菜单栏框选。" }
        if app.ready {
            return app.canRepeat ? "按快捷键后拖选英文，或按回车复用上次选区。" : "按快捷键框选 PDF 或图片中的英文，只翻译框内文字。"
        }
        if app.route.engine == .apple && !app.languagesReady {
            return app.hasPermission ? "下载英中语言包后即可离线翻译。" : "下载英中语言包并允许录屏，即可翻译其他应用中的英文。"
        }
        return "允许录屏后，即可框选其他应用中的英文。"
    }

    private var selectionDetails: String {
        if app.selectionShortcut.isEmpty { return "快捷键不可用，请重新设置或从菜单栏划词。" }
        return app.accessibilityReady ? "在网页或文稿中选中英文，再按快捷键查看译文。" :
            "允许辅助功能后，选中英文并按快捷键查看译文。"
    }

    private func translationRow<Actions:View>(_ action:ShortcutAction, details:String,
                                              @ViewBuilder actions:() -> Actions) -> some View {
        let keys = action == .capture ? app.shortcut : app.selectionShortcut
        return HStack(spacing:12) {
            Image(systemName:action == .capture ? "viewfinder" : "text.cursor")
                .font(.system(size:16)).foregroundStyle(Palette.secondary)
                .frame(width:20,height:24).accessibilityHidden(true)
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:8) {
                    Text(action.title+"翻译").font(.system(size:15,weight:.semibold))
                    Button { app.showShortcut(action) } label: {
                        if keys.isEmpty {
                            Text("设置快捷键").font(.system(size:12)).foregroundStyle(Palette.accent)
                        } else {
                            Keycaps(keys:keys)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("修改"+action.title+"快捷键").accessibilityValue(keys)
                    .help("修改"+action.title+"快捷键")
                }
                Text(details).font(.system(size:12)).foregroundStyle(Palette.secondary)
            }
            Spacer(minLength:0)
            HStack(spacing:8,content:actions).fixedSize()
        }.frame(minHeight:68)
    }

    private func ready(_ text:String) -> some View {
        Label(text,systemImage:"checkmark.circle")
            .font(.system(size:13,weight:.medium)).foregroundStyle(Palette.secondary)
    }

    private var statusBar: some View {
        HStack(spacing:8) {
            if !app.notice.isEmpty {
                Image(systemName:"exclamationmark.triangle").foregroundStyle(Palette.warning)
                Text(app.notice).foregroundStyle(Palette.warning)
            } else if app.route.engine == .apple {
                Image(nsImage:Brand.menuIcon).resizable().frame(width:16,height:16)
                Text("关闭窗口后，可从菜单栏打开译镜。")
            } else {
                Image(systemName:app.route.engine.icon)
                Text("练习和框选会将文字发送至 \(app.route.displayName.prefix(42))。截图保留在本机。")
            }
            Spacer(minLength:0)
            Button { app.refresh() } label: {
                Label("刷新状态",systemImage:"arrow.clockwise")
            }.buttonStyle(LensButton(.quiet,compact:true)).fixedSize()
        }.font(.system(size:12)).foregroundStyle(Palette.muted)
    }
}
