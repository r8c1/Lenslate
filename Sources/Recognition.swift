import AppKit
import ScreenCaptureKit
import Vision

enum ReaderError: LocalizedError {
    case displayGone, noText, translation, noSpace, alteredLiteral, unsupportedOCR
    var errorDescription: String? {
        switch self {
        case .displayGone: return "显示器已变化，请重新框选。"
        case .noText: return "未识别到原文，请检查翻译方向或放大文字后重试。"
        case .unsupportedOCR: return "本机不能识别该语言的图片文字，可使用输入翻译或划词翻译。"
        case .translation: return "没有可显示的译文，请检查翻译方向和语言包。"
        case .alteredLiteral: return "链接、路径或参数未能原样还原，已保留原文。"
        case .noSpace: return "文字太密，请放大原文或多选一些留白。"
        }
    }
}

struct CaptureArea {
    let displayID: CGDirectDisplayID
    let rect: CGRect  // local to the display, top-left origin
    let scale: CGFloat

    static func denied(_ error:Error) -> Bool {
        let failure = error as NSError
        return failure.domain == SCStreamErrorDomain && failure.code == SCStreamError.Code.userDeclined.rawValue
    }

    func capture() async throws -> CGImage {
        try Task.checkCancellation()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw ReaderError.displayGone
        }
        // Exclude only the temporary selection screens, not the user's other windows.
        let masks = content.windows.filter {
            $0.owningApplication?.processID == getpid() && $0.title == OverlayPanel.marker
        }
        return try await capture(using:SCContentFilter(display:display,excludingWindows:masks))
    }

    func capture(using filter:SCContentFilter) async throws -> CGImage {
        let config = SCStreamConfiguration()
        config.sourceRect = rect
        config.width = Int((rect.width * scale).rounded())
        config.height = Int((rect.height * scale).rounded())
        config.showsCursor = false
        try Task.checkCancellation()
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}

struct TextLine {
    let text: String
    let rect: CGRect
}

struct Paragraph {
    var lines: [TextLine]
    var source: TextLanguage = .english
    var rect: CGRect { lines.reduce(CGRect.null) { $0.union($1.rect) } }
    var text: String {
        var joined = ""
        for line in lines {
            if joined.hasSuffix("\u{00AD}") {
                joined.removeLast()
            } else if let last = joined.last, let first = line.text.first, last != "-",
                      !source.compact || (last.isASCII && first.isASCII) {
                joined += " "
            }
            joined += line.text
        }
        return joined
    }
    var lineHeight: CGFloat { lines.map(\.rect.height).sorted()[lines.count / 2] }
}

struct Reading {
    let direction: TranslationDirection
    let size: CGSize
    let segments: [Paragraph]
    let otherText: [CGRect]
    let pixels: Pixels?
    let verbatim: Set<Int>
    let selectionText: String?
    init(direction:TranslationDirection, selectedText:String) {
        // Direct text already has a reading order. No raster, OCR or
        // coordinates are needed to translate and copy it.
        let parts = selectedText.split(whereSeparator:\.isNewline).compactMap { line -> Paragraph? in
            let value = line.trimmingCharacters(in:.whitespaces)
            return value.isEmpty ? nil : Paragraph(lines:[TextLine(text:value,rect:.zero)])
        }
        self.init(direction:direction,size:.zero,segments:parts,otherText:[],pixels:nil,selectionText:selectedText)
    }
    init(direction:TranslationDirection, size:CGSize, segments:[Paragraph], otherText:[CGRect], pixels:Pixels?, selectionText:String? = nil) {
        self.direction = direction
        self.selectionText = selectionText
        self.size = size
        self.segments = segments
        self.otherText = otherText
        self.pixels = pixels
        verbatim = Set(segments.indices.filter {
            guard segments[$0].lines.count == 1 else { return false }
            let kind = ProtectedText.classify(segments[$0].text,source:direction.source)
            return selectionText == nil ? kind == .verbatim : kind != .prose
        })
    }
    var bounds: CGRect { CGRect(origin: .zero, size: size) }
}

enum OCR {
    private static let languages: [String]? = {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        return try? request.supportedRecognitionLanguages()
    }()
    static func identifier(_ language:TextLanguage) -> String? {
        guard let languages else { return language.rawValue }
        return language.recognitionLanguage(in:languages)
    }

    // Only the bundled example is used to initialize Vision. A first screenshot
    // can still use the lightweight English recognizer while this is in progress.
    @MainActor private(set) static var prepared = false
    @MainActor static func prepare(direction:TranslationDirection = .enZh) async {
        guard !prepared else { return }
        let sample = Example.rasterize { Example.settings.draw(direction:direction) }
        _ = try? await read(sample, size: Example.size, direction:direction)
        prepared = true
    }

    @MainActor static func readInteractive(_ image:CGImage,size:CGSize,direction:TranslationDirection) async throws -> Reading {
        if !prepared, direction.source.code == "en",
           let quick = try? await read(image,size:size,direction:direction,fast:true) { return quick }
        try Task.checkCancellation()
        return try await read(image,size:size,direction:direction)
    }

    static func read(_ image: CGImage, size: CGSize, direction:TranslationDirection, fast: Bool = false) async throws -> Reading {
        let request = VNRecognizeTextRequest()
        guard let primary = identifier(direction.source) else { throw ReaderError.unsupportedOCR }
        let quick = fast && direction.source.code == "en"
        request.recognitionLevel = quick ? .fast : .accurate
        request.recognitionLanguages = [primary]
        if !quick, let secondary = identifier(direction.source.code == "en" ? .chinese : .english) {
            request.recognitionLanguages.append(secondary)
        }
        request.usesLanguageCorrection = true
        request.minimumTextHeight = 0.002
        try Task.checkCancellation()
        try VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
        try Task.checkCancellation()
        let lines = (request.results ?? []).compactMap { observation -> TextLine? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let b = observation.boundingBox
            let rect = CGRect(x: b.minX * size.width, y: (1 - b.maxY) * size.height,
                              width: b.width * size.width, height: b.height * size.height)
            let value = candidate.confidence >= 0.28 ? candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "ﬁ",with:"fi").replacingOccurrences(of:"ﬂ",with:"fl") : ""
            return TextLine(text: value, rect: rect.intersection(CGRect(origin: .zero, size: size)))
        }.filter { $0.rect.height > 2 && $0.rect.width > 1 }
        var prose = [TextLine](), literals = [TextLine](), obstacles = [CGRect]()
        for line in lines {
            switch ProtectedText.classify(line.text,source:direction.source) {
            case .prose: prose.append(line)
            case .verbatim: literals.append(line)
            case .obstacle: obstacles.append(line.rect)
            }
        }
        let paragraphs = group(prose,source:direction.source,barriers:obstacles + literals.map(\.rect)) +
            literals.map { Paragraph(lines:[$0]) }
        guard !paragraphs.isEmpty else { throw ReaderError.noText }
        return Reading(direction:direction,size:size,segments:paragraphs,otherText:obstacles,pixels:Pixels(image,size:size))
    }

    static func group(_ lines: [TextLine], source:TextLanguage, barriers: [CGRect] = []) -> [Paragraph] {
        var groups: [Paragraph] = []
        for line in lines.sorted(by: {
            if $0.rect.minY != $1.rect.minY { return $0.rect.minY < $1.rect.minY }
            return source.rightToLeft ? $0.rect.maxX > $1.rect.maxX : $0.rect.minX < $1.rect.minX
        }) {
            let b = line.rect
            let found = groups.indices.reversed().first { i in
                guard let last = groups[i].lines.last else { return false }
                let a = last.rect, h = max(a.height, b.height), gap = b.minY - a.maxY
                guard gap >= -h * 0.24, gap < h * 0.82, abs(a.height-b.height) < h*0.31,
                      abs(source.rightToLeft ? a.maxX-b.maxX : a.minX-b.minX) < h,
                      b.minX < a.maxX, b.maxX > a.minX, groups[i].lines.count < 12,
                      !line.text.hasPrefix("•"), !line.text.hasPrefix("- ") else { return false }
                let end = ".!?;:。！？；：؟۔।".contains(last.text.last ?? ".")
                if !source.compact {
                    if source.code == "en",
                       InterfaceEnglish.lookup(Paragraph(lines:[last])) != nil ||
                       InterfaceEnglish.lookup(Paragraph(lines:[line])) != nil { return false }
                    let continues = line.text.first?.isLowercase == true || last.text.hasSuffix("-")
                    if end && (gap > h*0.42 || a.width < b.width*0.82) { return false }
                    guard (continues && last.text.count > 7) ||
                          (last.text.count >= 18 && !end) || last.text.count >= 40 else { return false }
                } else {
                    // A wrapped CJK line need not begin with a lower-case letter.
                    guard !end, last.text.count >= 8, a.width >= b.width*0.8, gap < h*0.65 else { return false }
                }
                let region = groups[i].rect.union(b)
                return !barriers.contains { region.intersects($0) } &&
                    !groups.indices.contains { $0 != i && groups[$0].rect.intersects(region) }
            }
            if let found { groups[found].lines.append(line) }
            else { groups.append(Paragraph(lines:[line],source:source)) }
        }
        return groups
    }
}
