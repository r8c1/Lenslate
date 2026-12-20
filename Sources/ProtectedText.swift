import Foundation

// The substitution table belongs to one paragraph in one translation plan.
// Only the masked string is allowed into a request, including its context.
struct ProtectedText {
    private static let literal = try! NSRegularExpression(pattern: #"""
    (?ix)
      `[^`\n]+`
    | "(?:[a-z]:[\\/]|[.~]{0,2}/|[a-z][\w+.-]*://)[^"\n]+"
    | '(?:[a-z]:[\\/]|[.~]{0,2}/|[a-z][\w+.-]*://)[^'\n]+'
    | (?<![\w-])--(?:api[-_]?key|token|access-token|password|secret|auth|output|config|file|input|path|url)\s+(?:"[^"]*"|'[^']*'|[^\s<>"']+)
    | (?<![\w-])--?[a-z][\w-]*(?:=(?:"[^"]*"|'[^']*'|[^\s<>"']+)|\s+(?:"[^"]*"|'[^']*'))?
    | (?:[a-z][\w+.-]*://|www\.)[^\s<>"']+
    | [\w.%+-]+@[\w.-]+\.[a-z]+
    | (?<![\w:])(?:[a-z]:[\\/]|[.~]{0,2}/|[\w.-]+/)(?:\\\x20|[^\s<>"'])+
    | ZXQ[0-9]+XZ
    """#)
    private static let marker = try! NSRegularExpression(pattern:"ZXQ[0-9]+XZ")
    private static let command = try! NSRegularExpression(pattern: #"""
    (?x) ^\s*(?:
       [$>]\s+ | (?:sudo|curl|wget|git|npm|pip3?|brew|python3?|chmod|mkdir|cd|rm|cp|mv|ssh)\s+
       | (?:let|var|const|export)\s+\w+\s*[:=] | (?:func|def|class)\s+\w+\s*[(\{:]+
       | import\s+[\w.]+\s*;?$
       | [\w.-]+\s*=\s*\S+ | [\w.]+\([^)]*\);?$
    )
    """#)

    let masked: String
    private let replacements: [(key:String,value:String)]

    init(_ source:String, start:Int = 1001) {
        let input = source as NSString
        var result = "", cursor = 0, pairs = [(String,String)]()
        for match in Self.literal.matches(in:source,range:NSRange(location:0,length:input.length)) {
            let range = match.range
            var value = input.substring(with:range)
            // Sentence endings and unpaired delimiters belong to the prose.
            while let last = value.last {
                if ".,;:!?。，；：！？".contains(last) { value.removeLast(); continue }
                if let open = [")":"(","]":"[","}":"{"][String(last)],
                   value.filter({ $0 == last }).count > value.filter({ String($0) == open }).count {
                    value.removeLast(); continue
                }
                break
            }
            guard !value.isEmpty else { continue }
            let key = "ZXQ\(start+pairs.count)XZ"
            result += input.substring(with:NSRange(location:cursor,length:range.location-cursor)) + key
            pairs.append((key,value))
            cursor = range.location + value.utf16.count
        }
        masked = result + input.substring(from:cursor)
        replacements = pairs
    }
    var count:Int { replacements.count }

    // Reject missing, duplicate or foreign markers before exposing any result.
    func restored(_ translation:String) -> String? {
        let input = translation as NSString
        let matches = Self.marker.matches(in:translation,range:NSRange(location:0,length:input.length))
        guard matches.count == replacements.count else { return nil }
        let result = NSMutableString(string:translation)
        for (match,pair) in zip(matches,replacements).reversed() {
            guard input.substring(with:match.range) == pair.key else { return nil }
            result.replaceCharacters(in:match.range,with:pair.value)
        }
        return result as String
    }

    enum Kind: Equatable {
        case prose, verbatim, obstacle
    }

    static func isCode(_ text:String) -> Bool {
        command.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) != nil ||
            (text.contains("_") && text.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" })
    }

    static func classify(_ text:String) -> Kind {
        guard text.contains(where:{ $0.isASCII && $0.isLetter }),
              !text.hasPrefix("⌘"), !text.hasPrefix("⇧⌘") else { return .obstacle }
        if isCode(text) { return .verbatim }
        let masked = ProtectedText(text).masked
        let rest = marker.stringByReplacingMatches(in:masked,range:NSRange(masked.startIndex...,in:masked),withTemplate:"")
        let letters = rest.filter { $0.isASCII && $0.isLetter }.count
        if letters == 0 { return .verbatim }
        return rest.filter { !$0.isASCII && $0.isLetter }.count < letters ? .prose : .obstacle
    }
}
