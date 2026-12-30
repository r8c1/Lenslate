import SwiftUI

struct EngineSettings: View {
    @ObservedObject var app: AppModel
    @LocalState private var drafts: EngineDrafts
    private var engine: Engine { drafts.engine }
    @LocalState private var confirmForget = false
    @LocalState private var confirmReuse = false
    @LocalState private var pending: (route:TranslationRoute, previous:String, action:Action)?
    private enum Action { case enable, test }
    @LocalState private var fluent = UserDefaults.standard.bool(forKey:"fluent")
    @LocalState private var work: Task<Void,Never>?
    @LocalState private var result = ""
    @LocalState private var failed = false
    private var sample:String { app.direction.source.sample }

    init(app:AppModel) {
        self.app = app
        _drafts = State(initialValue:EngineDrafts(current:app.route))
    }

    private var title:String {
        switch engine {
        case .apple: return "本机离线翻译"
        case .deepL: return "DeepL 翻译"
        case .ollama: return "本机 Ollama 服务"
        case .chat: return "兼容 Chat Completions 的接口"
        }
    }

    private var detail:String {
        switch engine {
        case .apple: return "截屏、文字识别和翻译都在这台 Mac 上完成。"
        case .deepL: return "支持 API Free 和 Pro。按段翻译，参考选区内的上下文。"
        case .ollama: return "启动服务并填写已下载的模型名。请确认服务不会将文字转发至云端。"
        case .chat: return "请填写可信服务的完整 HTTPS 接口地址。模型需支持按指令返回 JSON。"
        }
    }

    private var note:String {
        if engine == .apple {
            if #available(macOS 26.4,*) {
                return "质量优先可能更慢。若 Apple 智能不可用，两种偏好都会使用标准模型，译文可能相同。"
            }
            return "英译中时，常用菜单和按钮优先使用本地术语。关闭窗口后仍可用翻译快捷键。"
        }
        if engine == .ollama {
            return "启用后会记住模型，停顿后自动向 127.0.0.1:11434 发送待译文字。试译只发送上方例句。"
        }
        return "启用后，配置和密钥保存在本机钥匙串，重启后继续使用。输入停顿时会自动发送原文，服务可能计费。试译只发送上方例句，截图始终留在本机。"
    }

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("翻译引擎").font(.system(size:20,weight:.semibold))
                Spacer()
                Text(app.direction.title).foregroundStyle(Palette.secondary)
            }
            Picker("翻译引擎",selection:Binding(get:{ engine },set:select)) {
                ForEach(Engine.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.large).frame(maxWidth:.infinity)
            .disabled(work != nil)
            if !app.engineWarning.isEmpty {
                Text(app.engineWarning).font(.system(size:12)).foregroundStyle(Palette.warning)
            }
            configuration.id(engine)
            sampleResult
            Divider()
            Text(note).font(.system(size:12)).foregroundStyle(Palette.secondary)
                .lineSpacing(4).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:8) {
                if work == nil {
                    Button(compareApple ? "对比试译" : "测试翻译") { submit(.test) }
                        .disabled(engine == .apple && !canTestApple)
                    if drafts.hasSavedProfile {
                        Button("删除配置…") { confirmForget = true }
                    }
                } else {
                    ProgressView().controlSize(.small)
                    Button("停止测试") { cancel() }
                }
                Spacer()
                Button("取消") { cancel(); app.editingEngine = false }.keyboardShortcut(.cancelAction)
                Button(engine.cloud ? "启用云端翻译" : "启用此引擎") { submit(.enable) }
                    .buttonStyle(LensButton(.primary)).keyboardShortcut(.defaultAction).disabled(work != nil)
            }.buttonStyle(LensButton())
        }
        .onChange(of:drafts[engine]) { result = "" }
        .alert("要将原密钥用于新地址吗？",isPresented:$confirmReuse,presenting:pending) { change in
            Button("取消",role:.cancel) {}
            Button(change.action == .test ? "确认并试译" : "确认并启用") { perform(change.action,route:change.route) }
        } message: { change in
            Text(verbatim:"原地址：\(change.previous)\n新地址：\(change.route.url?.absoluteString ?? "")\n请确认你信任新地址，或取消后更换密钥。")
        }
        .alert("删除\(engine.rawValue)的配置？",isPresented:$confirmForget) {
            Button("取消",role:.cancel) {}
            Button("删除",role:.destructive) {
                do {
                    try app.forget(engine)
                    drafts.clearCurrent()
                    result = ""
                } catch { showError(error) }
            }
        } message: {
            Text("将移除该引擎保存在本机的配置和密钥。若正在使用该引擎，将切回 Apple 离线。")
        }
        .onDisappear { cancel() }
        .padding(24).frame(width:552)
        .foregroundStyle(Palette.ink).tint(Palette.accent).background(Palette.background)
    }

    private var configuration: some View {
        VStack(alignment:.leading,spacing:12) {
            VStack(alignment:.leading,spacing:4) {
                Label(title,systemImage:engine.icon).font(.system(size:15,weight:.semibold))
                Text(detail).font(.system(size:13)).foregroundStyle(Palette.secondary)
                    .lineSpacing(4).fixedSize(horizontal:false,vertical:true)
            }
            Divider()
            if engine == .apple {
                HStack(spacing:8) {
                    Label(app.languagesReady ? "离线语言包已就绪" : (app.unsupported ? "此方向暂不支持" : "离线语言包未就绪"),
                          systemImage:app.languagesReady ? "checkmark.circle" : "arrow.down.circle")
                        .foregroundStyle(app.languagesReady ? Palette.secondary : Palette.warning)
                    Spacer(minLength:0)
                    if #available(macOS 26.4,*) {
                        Picker("翻译偏好",selection:$fluent) {
                            Text("速度优先").tag(false)
                            Text("质量优先").tag(true)
                        }.pickerStyle(.segmented).fixedSize()
                    }
                }
            } else {
                Grid(alignment:.leading,horizontalSpacing:12,verticalSpacing:12) {
                    if engine == .chat {
                        GridRow {
                            Text("接口地址")
                            TextField("https://example.com/v1/chat/completions",text:$drafts[engine].endpoint)
                        }
                    }
                    if engine == .ollama || engine == .chat {
                        GridRow {
                            Text("模型名称")
                            TextField(engine == .ollama ? "例如 qwen2.5:7b" : "服务商提供的模型 ID",text:$drafts[engine].model)
                        }
                    }
                    if engine.cloud {
                        GridRow {
                            Text("API 密钥")
                            SecureField("启用后保存到钥匙串",text:$drafts[engine].key)
                        }
                    }
                }.textFieldStyle(.roundedBorder).controlSize(.large)
                if #available(macOS 26,*), app.languagesReady {
                    Toggle("等待时先显示 Apple 初译",isOn:$drafts[engine].preview).toggleStyle(.checkbox)
                }
            }
        }
        .disabled(work != nil).padding(16).frame(maxWidth:.infinity,alignment:.leading)
        .paperPanel()
    }

    private var sampleResult: some View {
        VStack(alignment:.leading,spacing:8) {
            Text("试译").font(.system(size:14,weight:.semibold))
            Text(sample).font(.system(size:14)).foregroundStyle(Palette.secondary)
            if !result.isEmpty {
                Text(result).foregroundStyle(failed ? Palette.warning : Palette.accent)
                    .monospacedDigit().lineSpacing(4).lineLimit(4)
                    .fixedSize(horizontal:false,vertical:true)
            } else {
                Text(work == nil ? "试译后可查看译文和耗时。" : "正在试译…")
                    .foregroundStyle(Palette.muted)
            }
        }.font(.system(size:13))
    }

    private var canTestApple:Bool {
        if #available(macOS 26,*) { return app.languagesReady }
        return false
    }
    private var compareApple:Bool {
        if #available(macOS 26.4,*) { return engine == .apple }
        return false
    }

    private func showError(_ error:Error) {
        failed = true
        result = Translator.message(error)
    }

    private func select(_ next:Engine) {
        do {
            try drafts.select(next,from:app.engines)
            result = ""
        } catch { showError(error) }
    }

    private func submit(_ action:Action) {
        do {
            let route = try drafts[engine].route(for:engine,direction:app.direction)
            if let previous = drafts.previousEndpoint(for:route) {
                pending = (route,previous,action)
                confirmReuse = true
                return
            }
            perform(action,route:route)
        } catch { showError(error) }
    }

    private func perform(_ action:Action, route:TranslationRoute) {
        if action == .test { test(route); return }
        do {
            try app.enable(route)
            if engine == .apple { UserDefaults.standard.set(fluent,forKey:"fluent") }
            app.editingEngine = false
        } catch { showError(error) }
    }

    private func cancel() {
        work?.cancel()
        work = nil
    }

    private func test(_ route:TranslationRoute) {
        result = ""
        work = Task { @MainActor in
            defer { if !Task.isCancelled { work = nil } }
            do {
                let line = TextLine(text:sample,rect:CGRect(x:0,y:0,width:400,height:20))
                let page = Reading(direction:route.direction,size:line.rect.size,segments:[Paragraph(lines:[line])],otherText:[],pixels:nil)
                let compare = compareApple
                var lines: [String] = []
                for quality in compare ? [false,true] : [false] {
                    let start = ProcessInfo.processInfo.systemUptime
                    let output: [Int:String]
                    if #available(macOS 26.4,*), compare {
                        let session = route.direction.session(fluent:quality)
                        output = try await Translator.run(page,route:route,apple:session)
                    } else {
                        output = try await Translator.run(page,route:route)
                    }
                    try Task.checkCancellation()
                    guard let text = output[0] else { throw EngineError.response }
                    let time = Int((ProcessInfo.processInfo.systemUptime-start)*1000)
                    let prefix = compare ? (quality ? "质量优先    " : "速度优先    ") : ""
                    lines.append("\(prefix)\(text)  ·  \(time) ms")
                    failed = false; result = lines.joined(separator:"\n")
                }
            } catch {
                guard !Task.isCancelled else { return }
                failed = true; result = Translator.message(error)
            }
        }
    }
}
