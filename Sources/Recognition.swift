import AppKit
import ScreenCaptureKit
import Vision

enum ReaderError: LocalizedError {
    case displayGone, noText, translation, noSpace
    var errorDescription: String? {
        switch self {
        case .displayGone: return "显示器已变化，请重新框选。"
        case .noText: return "没有识别到英文，请放大原文后重新框选。"
        case .translation: return "没有可显示的译文，请检查英中语言包。"
        case .noSpace: return "文字太密，请放大原文或多选一些留白。"
        }
    }
}

struct CaptureArea {
    let displayID: CGDirectDisplayID
    let rect: CGRect  // local to the display, top-left origin
    let scale: CGFloat

    func capture() async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw ReaderError.displayGone
        }
        // Exclude only the temporary selection screens, not the user's other windows.
        let masks = content.windows.filter {
            $0.owningApplication?.processID == getpid() && $0.title == OverlayPanel.marker
        }
        let filter = SCContentFilter(display: display, excludingWindows: masks)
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
    var translatable: Bool {
        let letters = text.filter { $0.isASCII && $0.isLetter }.count
        guard letters > 0, !text.contains("://"), !text.hasPrefix("www."),
              !text.hasPrefix("/"), !text.hasPrefix("~/"), !text.hasPrefix("--"),
              !text.hasPrefix("⌘"), !text.hasPrefix("⇧⌘") else { return false }
        if !text.contains(" ") && (text.contains("@") || text.contains("_") || text.contains("/")) { return false }
        return text.filter { !$0.isASCII && $0.isLetter }.count < letters
    }
}

struct Paragraph {
    var lines: [TextLine]
    var rect: CGRect { lines.reduce(CGRect.null) { $0.union($1.rect) } }
    var text: String {
        var joined = ""
        for line in lines {
            if joined.hasSuffix("\u{00AD}") {
                joined.removeLast()
            } else if !joined.isEmpty && !joined.hasSuffix("-") {
                joined += " "
            }
            joined += line.text
        }
        return joined
    }
    var lineHeight: CGFloat { lines.map(\.rect.height).sorted()[lines.count / 2] }
}

struct Reading {
    let size: CGSize
    let segments: [Paragraph]
    let otherText: [CGRect]
    let pixels: Pixels?
    var bounds: CGRect { CGRect(origin: .zero, size: size) }
}

enum OCR {
    // Only the bundled example is used to initialize Vision. A first screenshot
    // can still use the lightweight English recognizer while this is in progress.
    @MainActor private(set) static var prepared = false
    @MainActor static func prepare() async {
        guard !prepared else { return }
        let sample = Example.settings.image()
        _ = try? await read(sample, size: Example.size)
        prepared = true
    }

    @MainActor static func readInteractive(_ image:CGImage,size:CGSize) async throws -> Reading {
        if !prepared, let quick = try? await read(image,size:size,fast:true) { return quick }
        try Task.checkCancellation()
        return try await read(image,size:size)
    }

    static func read(_ image: CGImage, size: CGSize, fast: Bool = false) async throws -> Reading {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = fast ? .fast : .accurate
        request.recognitionLanguages = fast ? ["en-US"] : ["en-US", "zh-Hans"]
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
        let paragraphs = group(lines.filter(\.translatable), barriers: lines.filter { !$0.translatable }.map(\.rect))
        guard !paragraphs.isEmpty else { throw ReaderError.noText }
        return Reading(size: size, segments: paragraphs, otherText: lines.filter { !$0.translatable }.map(\.rect),
                       pixels: Pixels(image, size: size))
    }

    static func group(_ lines: [TextLine], barriers: [CGRect] = []) -> [Paragraph] {
        var groups: [Paragraph] = []
        for line in lines.sorted(by: {
            $0.rect.minY == $1.rect.minY ? $0.rect.minX < $1.rect.minX : $0.rect.minY < $1.rect.minY
        }) {
            let b = line.rect
            let found = groups.indices.reversed().first { i in
                guard let last = groups[i].lines.last else { return false }
                let a = last.rect, h = max(a.height, b.height), gap = b.minY - a.maxY
                guard gap >= -h * 0.24, gap < h * 0.82, abs(a.height-b.height) < h*0.31,
                      abs(a.minX-b.minX) < h, b.minX < a.maxX, groups[i].lines.count < 12,
                      !line.text.hasPrefix("•"), !line.text.hasPrefix("- "),
                      InterfaceEnglish.lookup(Paragraph(lines:[last])) == nil,
                      InterfaceEnglish.lookup(Paragraph(lines:[line])) == nil else { return false }
                let end = ".!?;:".contains(last.text.last ?? ".")
                let continues = line.text.first?.isLowercase == true || last.text.hasSuffix("-")
                if end && (gap > h*0.42 || a.width < b.width*0.82) { return false }
                guard (continues && last.text.count > 7) ||
                      (last.text.count >= 18 && !end) || last.text.count >= 40 else { return false }
                let region = groups[i].rect.union(b)
                return !barriers.contains { region.intersects($0) } &&
                    !groups.indices.contains { $0 != i && groups[$0].rect.intersects(region) }
            }
            if let found { groups[found].lines.append(line) }
            else { groups.append(Paragraph(lines: [line])) }
        }
        return groups
    }
}
