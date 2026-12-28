import Foundation
import Translation

struct TextLanguage: Hashable, Sendable {
    let rawValue: String
    let code: String
    let script: String

    init(_ identifier:String) {
        let language = Locale.Language(identifier:identifier)
        code = language.languageCode?.identifier ?? identifier
        script = language.script?.identifier ?? ""
        switch language.minimalIdentifier {
        case "zh": rawValue = "zh-Hans"
        case "zh-TW": rawValue = "zh-Hant"
        default: rawValue = language.minimalIdentifier
        }
    }
    static let chinese = TextLanguage("zh-Hans")
    static let english = TextLanguage("en")
    static let japanese = TextLanguage("ja")
    static let traditional = TextLanguage("zh-Hant")
    static let frequent = [chinese,english,japanese,TextLanguage("ko"),traditional]

    private static let display = Locale(identifier:"zh-Hans")
    var name: String {
        switch rawValue {
        case "zh-Hans": return "简体中文"
        case "zh-Hant": return "繁体中文"
        case "en": return "英语"
        case "en-GB": return "英语（英国）"
        case "ar-AE": return "阿拉伯语"
        case "pt": return "葡萄牙语（巴西）"
        default: return Self.display.localizedString(forIdentifier:rawValue) ?? rawValue
        }
    }
    var nativeName: String {
        let local = Locale(identifier:rawValue)
        let native = local.localizedString(forIdentifier:rawValue) ?? rawValue
        return native == name ? rawValue : native
    }
    func matches(_ query:String) -> Bool {
        let term = query.trimmingCharacters(in:.whitespacesAndNewlines)
        if term.isEmpty { return true }
        let englishName = Locale(identifier:"en").localizedString(forIdentifier:rawValue) ?? ""
        return [name,nativeName,rawValue,englishName].contains { $0.localizedStandardContains(term) }
    }
    var locale: Locale.Language { Locale.Language(identifier:rawValue) }
    var compact: Bool { ["zh","ja","yue","th","km","lo","my"].contains(code) }
    var rightToLeft: Bool { locale.characterDirection == .rightToLeft }

    // Vision and Translation publish separate lists, often with different region tags.
    func recognitionLanguage(in identifiers:[String]) -> String? {
        if let match = identifiers.first(where:{ $0 == rawValue }) { return match }
        return identifiers.first {
            let candidate = Locale.Language(identifier:$0)
            return candidate.languageCode?.identifier == code && candidate.script?.identifier == script
        }
    }

    var deepLSource: String { code.uppercased() }
    var deepLTarget: String {
        switch rawValue {
        case "zh-Hans","zh-Hant","en-GB","pt-PT": return rawValue.uppercased()
        case "en": return "EN-US"
        case "pt": return "PT-BR"
        default: return code.uppercased()
        }
    }

    static func sorted(_ languages:Set<Self>) -> [Self] {
        let priority = frequent.filter { languages.contains($0) }
        return priority + languages.subtracting(priority).sorted {
            $0.name.compare($1.name,locale:display) == .orderedAscending
        }
    }

    static func systemLanguages() async -> [Self] {
        let languages = await LanguageAvailability().supportedLanguages
        return sorted(Set(languages.map { Self($0.minimalIdentifier) }))
    }

    // A local menu must not call a third party when the user opens the window.
    private static let common = Set("ar-AE bg cs da de el en en-GB es et fi fr he hu id it ja ko lt lv nb nl pl pt pt-PT ro ru sk sl sv th tr uk vi zh-Hans zh-Hant"
        .split(separator:" ").map { Self(String($0)) })
    private static let additional = Set("af az bn ca cy fa fil ga gu hi hr hy is ka km lo mk ml mn mr ms my ne pa si sq sr sw ta te ur uz"
        .split(separator:" ").map { Self(String($0)) })
    static func choices(for engine:Engine,apple:[Self]) -> [Self] {
        switch engine {
        case .apple: return apple
        case .deepL: return sorted(common)
        case .ollama,.chat: return sorted(common.union(additional).union(apple))
        }
    }
}

struct TranslationDirection: Hashable, Sendable {
    let source: TextLanguage
    let target: TextLanguage

    private init(_ source:TextLanguage,_ target:TextLanguage) {
        self.source = source
        self.target = target
    }

    static let zhEn = Self(.chinese,.english)
    static let enZh = zhEn.reversed
    static let zhJa = Self(.chinese,.japanese)
    static let jaZh = zhJa.reversed

    var reversed: Self { Self(target,source) }
    var title: String { source.name + " → " + target.name }

    func choosingSource(_ language: TextLanguage) -> Self {
        // Apple rejects same-language translations even between regional variants.
        Self(language,language.code == target.code ? source : target)
    }
    func choosingTarget(_ language:TextLanguage) -> Self {
        reversed.choosingSource(language).reversed
    }

    var rawValue: String { source.rawValue + ">" + target.rawValue }
    init?(rawValue:String) {
        switch rawValue {
        case "zhEn": self = .zhEn
        case "enZh": self = .enZh
        case "zhJa": self = .zhJa
        case "jaZh": self = .jaZh
        default:
            let parts = rawValue.components(separatedBy:">")
            guard parts.count == 2, parts.allSatisfy({
                $0.range(of:#"^[a-z]{2,3}(?:-[A-Za-z0-9]{2,8})*$"#,options:.regularExpression) != nil
            }) else { return nil }
            let source = TextLanguage(parts[0]), target = TextLanguage(parts[1])
            guard source.code != target.code else { return nil }
            self.init(source,target)
        }
    }

    static let preference = "translationDirection.v1"
    static func load(from defaults: UserDefaults) -> Self {
        if let value = defaults.string(forKey:preference) { return Self(rawValue:value) ?? .zhEn }
        let previous = [SavedRegion.key, "mode", "fluent", ShortcutAction.capture.preference, ShortcutAction.selection.preference]
        return previous.contains { defaults.object(forKey:$0) != nil } ? .enZh : .zhEn
    }

    var configuration: TranslationSession.Configuration {
        .init(source:source.locale,target:target.locale)
    }
    func status() async -> LanguageAvailability.Status {
        await LanguageAvailability().status(from:source.locale,to:target.locale)
    }

    @available(macOS 26, *)
    func session(fluent: Bool) -> TranslationSession {
        if #available(macOS 26.4,*), fluent {
            return TranslationSession(installedSource:source.locale,target:target.locale,preferredStrategy:.highFidelity)
        }
        return TranslationSession(installedSource:source.locale,target:target.locale)
    }

    func finish(_ text:String) -> String {
        target.code == "zh" ? InterfaceEnglish.finish(text) : text.trimmingCharacters(in:.whitespacesAndNewlines)
    }
}
