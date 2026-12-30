import SwiftUI
import Translation

@MainActor
final class InputTranslation: ObservableObject {
    struct Request: Identifiable {
        let id = UUID()
        let reading: Reading
        let route: TranslationRoute
    }

    @Published var source = "" {
        didSet {
            guard source != oldValue else { return }
            resetResult()
            schedule()
        }
    }
    @Published private(set) var request: Request?
    @Published private(set) var result = ""
    @Published private(set) var failure = ""
    @Published private(set) var copySucceeded: Bool?
    private var feedback: Task<Void,Never>?
    private var pending: Task<Void,Never>?
    var onAutomaticTranslation: (() -> Void)?
    var composing: () -> Bool = {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true
    }

    var isBlank: Bool { source.allSatisfy(\.isWhitespace) }

    func schedule() {
        guard !isBlank, request == nil, result.isEmpty, failure.isEmpty, pending == nil else { return }
        pending = Task { [weak self] in
            // Wait for the input method to commit even when the user pauses
            // over the candidate list. Each edit cancels the previous timer.
            repeat {
                try? await Task.sleep(for:.milliseconds(600))
                guard !Task.isCancelled else { return }
            } while self?.composing() == true
            self?.pending = nil
            self?.onAutomaticTranslation?()
        }
    }

    func cancel() {
        pending?.cancel()
        pending = nil
        request = nil
    }

    func resetResult() {
        guard pending != nil || request != nil || !result.isEmpty || !failure.isEmpty else { return }
        cancel()
        result = ""
        failure = ""
        feedback?.cancel()
        copySucceeded = nil
    }

    func start(route:TranslationRoute) {
        guard request == nil, !isBlank else { return }
        resetResult()
        let reading = Reading(direction:route.direction,selectedText:source)
        guard reading.verbatim.count < reading.segments.count else {
            failure = "未找到可翻译的\(route.direction.source.name)文字，请检查原文或翻译方向。"
            return
        }
        request = Request(reading:reading,route:route)
    }

    func run(_ job:Request, session:TranslationSession? = nil,
             transport:@escaping TranslationAPI.Transport = TranslationAPI.send) async {
        guard request?.id == job.id else { return }
        defer { if request?.id == job.id { request = nil } }
        do {
            let values = try await Translator.run(job.reading,route:job.route,apple:session,
                                                  transport:transport,beforeBatch:{
                guard self.request?.id == job.id else { throw CancellationError() }
            })
            try Task.checkCancellation()
            guard request?.id == job.id else { return }
            result = try Self.assemble(job.reading,translations:values)
        } catch {
            guard !Task.isCancelled, request?.id == job.id else { return }
            failure = Translator.message(error)
        }
    }

    // Direct text retains its line breaks and any lines that did not need
    // translation. Never offer a partial response as a complete copy.
    private static func assemble(_ reading:Reading, translations:[Int:String]) throws -> String {
        guard let text = reading.selectionText else { throw ReaderError.translation }
        var output = "", cursor = text.startIndex
        for (id,segment) in reading.segments.enumerated() {
            guard let range = text.range(of:segment.text,options:.literal,range:cursor..<text.endIndex) else {
                throw ReaderError.translation
            }
            output += text[cursor..<range.lowerBound]
            if reading.verbatim.contains(id) {
                output += segment.text
            } else if let translated = translations[id], !translated.isEmpty {
                output += translated
            } else {
                throw ReaderError.translation
            }
            cursor = range.upperBound
        }
        output += text[cursor...]
        return output
    }

    func copy(to board:NSPasteboard = .general) {
        guard !result.isEmpty else { return }
        board.clearContents()
        copySucceeded = board.setString(result,forType:.string)
        feedback?.cancel()
        feedback = Task { [weak self] in
            try? await Task.sleep(for:.seconds(1.4))
            if !Task.isCancelled { self?.copySucceeded = nil }
        }
    }
}

struct InputTranslationView: View {
    @ObservedObject var app: AppModel
    @ObservedObject var input: InputTranslation
    @FocusState private var typing: Bool

    var body: some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:16) {
                LanguageMenu(app:app,source:true).padding(.leading,-8)
                editor
                sourceActions
            }
            .padding(.horizontal,24)
            .frame(maxWidth:.infinity)

            Rectangle().fill(Palette.rule).frame(width:1).padding(.top,44)

            VStack(alignment:.leading,spacing:16) {
                HStack(spacing:8) {
                    LanguageMenu(app:app,source:false).padding(.leading,-8)
                    Spacer(minLength:0)
                    if app.direction != .zhEn {
                        Button("切换到中译英") { app.select(.zhEn) }
                            .buttonStyle(LensButton(.quiet,compact:true)).disabled(app.downloading).fixedSize()
                    }
                }
                output.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                Button { input.copy() } label: {
                    Label(copyTitle,systemImage:input.copySucceeded == true ? "checkmark" : "doc.on.doc")
                        .frame(minWidth:76)
                }
                .buttonStyle(LensButton(.quiet)).disabled(input.result.isEmpty)
                .frame(maxWidth:.infinity,alignment:.trailing)
            }
            .padding(.horizontal,24)
            .frame(maxWidth:.infinity)
        }
        .overlay(alignment:.top) { SwapLanguages(app:app) }
        .padding(.vertical,20)
        .background {
            if let job = input.request {
                if #unavailable(macOS 26), job.route.engine == .apple {
                    SessionHost(direction:job.route.direction) { session in
                        await input.run(job,session:session)
                    }.id(job.id)
                } else {
                    Color.clear.task(id:job.id) { await input.run(job) }
                }
            }
        }
        .task(id:app.inputFocusID) {
            await Task.yield()
            guard !Task.isCancelled, app.homeTab == .input, !app.editingEngine, !app.editingShortcut else { return }
            typing = true
        }
    }

    private var editor: some View {
        TextEditor(text:$input.source)
            .scrollContentBackground(.hidden)
            .focused($typing)
            .accessibilityLabel("输入原文")
            // NSTextView applies a five-point inset on both sides of its text container.
            .padding(.horizontal,-5)
            .overlay(alignment:.topLeading) {
                if input.source.isEmpty {
                    Text("输入或粘贴文字，停顿后自动翻译")
                        .foregroundStyle(Palette.muted).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .font(.system(size:17)).lineSpacing(6)
    }

    private var sourceActions: some View {
        HStack(spacing:8) {
            if !input.source.isEmpty {
                Text("\(input.source.count) 字").monospacedDigit().foregroundStyle(Palette.muted)
                Button {
                    input.source = ""
                    typing = true
                } label: {
                    Image(systemName:"xmark.circle").font(.system(size:16))
                }
                .buttonStyle(LensButton(.quiet,compact:true))
                .help("清空原文和译文").accessibilityLabel("清空原文和译文")
            }
            Spacer()
            if input.request != nil {
                Button("取消") { input.cancel() }.buttonStyle(LensButton())
            } else {
                Button { app.translateInput() } label: {
                    HStack(spacing:12) {
                        Text(input.failure.isEmpty ? "翻译" : "重试")
                        Text("⌘↩").opacity(0.8).accessibilityHidden(true)
                    }
                }
                .buttonStyle(LensButton(.primary))
                .keyboardShortcut(.return,modifiers:.command)
                .disabled(input.isBlank || !app.textReady || app.downloading)
            }
        }.font(.system(size:12)).frame(height:32)
    }

    @ViewBuilder private var output: some View {
        if input.request != nil {
            HStack(spacing:8) {
                ProgressView().controlSize(.small)
                Text("正在翻译…").foregroundStyle(Palette.secondary)
            }
        } else if !input.failure.isEmpty {
            Text(input.failure).foregroundStyle(Palette.warning).lineSpacing(4)
        } else if input.result.isEmpty {
            Text("译文").font(.system(size:17)).foregroundStyle(Palette.muted)
        } else {
            ScrollView {
                Text(verbatim:input.result)
                    .font(.system(size:17)).lineSpacing(6).textSelection(.enabled)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }
        }
    }

    private var copyTitle: String {
        if let copied = input.copySucceeded { return copied ? "已复制" : "复制失败" }
        return app.direction.target.code == "en" ? "复制英文" : "复制译文"
    }
}
