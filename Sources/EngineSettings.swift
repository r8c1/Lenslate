import SwiftUI

struct EngineSettings: View {
    @ObservedObject var app: AppModel
    @LocalState private var engine: Engine
    @LocalState private var endpoint: String
    @LocalState private var name: String
    @LocalState private var token: String
    @LocalState private var preview: Bool
    @LocalState private var fluent = UserDefaults.standard.bool(forKey:"fluent")
    @LocalState private var work: Task<Void,Never>?
    @LocalState private var result = ""
    @LocalState private var failed = false
    private var sample:String { app.direction.source.sample }

    init(app:AppModel) {
        self.app = app
        let current = app.route
        _engine = State(initialValue:current.engine)
        _endpoint = State(initialValue:current.engine == .chat ? current.url?.absoluteString ?? "" : "")
        _name = State(initialValue:current.model)
        _token = State(initialValue:current.key)
        _preview = State(initialValue:current.engine == .apple || current.preview)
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
            return "仅向 127.0.0.1:11434 发送待译文字。语种支持取决于模型，试译只发送上方例句。"
        }
        return "启用后，将向所选服务发送待译文字，不上传截图。试译只发送上方例句，服务可能计费。密钥仅本次运行有效，重启后恢复 Apple 离线。"
    }

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("翻译引擎").font(.system(size:20,weight:.semibold))
                Spacer()
                Text(app.direction.title).foregroundStyle(Palette.secondary)
            }
            Picker("翻译引擎",selection:$engine) {
                ForEach(Engine.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.large).frame(maxWidth:.infinity)
            .disabled(work != nil)
            .onChange(of:engine) { _,new in
                let current = app.route
                token = new == current.engine ? current.key : ""
                endpoint = new == .chat && new == current.engine ? current.url?.absoluteString ?? "" : ""
                name = new == current.engine ? current.model : ""
                result = ""
            }
            configuration
            sampleResult
            Divider()
            Text(note).font(.system(size:12)).foregroundStyle(Palette.secondary)
                .lineSpacing(4).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:8) {
                if work == nil {
                    Button(compareApple ? "对比试译" : "测试翻译") { test() }
                        .disabled(engine == .apple && !canTestApple)
                } else {
                    ProgressView().controlSize(.small)
                    Button("停止测试") { cancel() }
                }
                Spacer()
                Button("取消") { cancel(); app.editingEngine = false }.keyboardShortcut(.cancelAction)
                Button(engine.cloud ? "启用云端翻译" : "启用此引擎") { apply() }
                    .buttonStyle(LensButton(.primary)).keyboardShortcut(.defaultAction).disabled(work != nil)
            }.buttonStyle(LensButton())
        }
        .onChange(of:endpoint) { result = "" }
        .onChange(of:token) { result = "" }
        .onChange(of:name) { result = "" }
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
                            TextField("https://example.com/v1/chat/completions",text:Binding(
                                get:{ endpoint },set:{ if endpoint != $0 { token = "" }; endpoint = $0 }))
                        }
                    }
                    if engine == .ollama || engine == .chat {
                        GridRow {
                            Text("模型名称")
                            TextField(engine == .ollama ? "例如 qwen2.5:7b" : "服务商提供的模型 ID",text:$name)
                        }
                    }
                    if engine.cloud {
                        GridRow {
                            Text("API 密钥")
                            SecureField("仅用于本次运行",text:$token)
                        }
                    }
                }.textFieldStyle(.roundedBorder).controlSize(.large)
                if #available(macOS 26,*), app.languagesReady {
                    Toggle("等待时先显示 Apple 初译",isOn:$preview).toggleStyle(.checkbox)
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

    private func route() throws -> TranslationRoute {
        try TranslationRoute.configured(engine,direction:app.direction,endpoint:endpoint,model:name,key:token,preview:preview)
    }

    private func apply() {
        do {
            if engine == .apple { UserDefaults.standard.set(fluent,forKey:"fluent") }
            app.route = try route()
            app.editingEngine = false
        } catch { failed = true; result = Translator.message(error) }
    }

    private func cancel() {
        work?.cancel()
        work = nil
    }

    private func test() {
        result = ""
        work = Task { @MainActor in
            defer { if !Task.isCancelled { work = nil } }
            do {
                let route = try route()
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
