import Foundation
import Security

extension Engine {
    // Display names can change independently from saved settings.
    var preferenceID: String {
        switch self {
        case .apple: return "apple"
        case .deepL: return "deepl"
        case .ollama: return "ollama"
        case .chat: return "chat"
        }
    }
}

struct EngineProfile: Codable, Equatable {
    var endpoint = ""
    var model = ""
    var key = ""
    var preview = true

    init() {}
    init(_ route:TranslationRoute) {
        if route.engine == .chat { endpoint = route.url?.absoluteString ?? "" }
        model = route.model
        key = route.key
        preview = route.preview
    }

    func route(for engine:Engine, direction:TranslationDirection) throws -> TranslationRoute {
        try .configured(engine,direction:direction,endpoint:endpoint,model:model,key:key,preview:preview)
    }
}

// Keep each service's credential and destination together so changing a
// preference on disk cannot redirect an existing API key.
protocol EngineKeychain {
    func read(_ account:String) throws -> Data?
    func write(_ data:Data?, account:String) throws
}

struct LoginKeychain: EngineKeychain {
    let service: String
    init(service:String = "local.zero.InPlaceTranslate.engines.v1") { self.service = service }

    private func query(_ account:String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:service, kSecAttrAccount as String:account]
    }

    func read(_ account:String) throws -> Data? {
        var request = query(account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary,&item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw EngineError.keychain }
        return data
    }

    func write(_ data:Data?, account:String) throws {
        var request = query(account)
        guard let data else {
            let status = SecItemDelete(request as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw EngineError.keychain }
            return
        }
        let update = [kSecValueData as String:data]
        var status = SecItemUpdate(request as CFDictionary,update as CFDictionary)
        if status == errSecItemNotFound {
            request[kSecValueData as String] = data
            status = SecItemAdd(request as CFDictionary,nil)
        }
        guard status == errSecSuccess else { throw EngineError.keychain }
    }
}

struct EnginePreferences {
    let defaults: UserDefaults
    let keychain: EngineKeychain
    private let selection = "activeEngine.v1"
    private let localProfile = "ollamaProfile.v1"

    var active: Engine {
        let id = defaults.string(forKey:selection)
        return Engine.allCases.first { $0.preferenceID == id } ?? .apple
    }

    func load(_ engine:Engine) throws -> EngineProfile? {
        let data: Data?
        switch engine {
        case .apple: return nil
        case .ollama: data = defaults.data(forKey:localProfile)
        case .deepL,.chat: data = try keychain.read(engine.preferenceID)
        }
        guard let data else { return nil }
        // A malformed record can be replaced explicitly from the settings
        // sheet. Keychain access errors above must still stop the edit.
        return try? JSONDecoder().decode(EngineProfile.self,from:data)
    }

    func restore(direction:TranslationDirection) throws -> TranslationRoute {
        let engine = active
        if engine == .apple { return .apple(direction) }
        guard let profile = try load(engine) else { throw EngineError.invalidProfile }
        return try profile.route(for:engine,direction:direction)
    }

    func save(_ route:TranslationRoute) throws {
        // Only a validated route can be persisted. Ollama routes never contain a key.
        if route.engine != .apple {
            let data = try JSONEncoder().encode(EngineProfile(route))
            if route.engine.cloud {
                try keychain.write(data,account:route.engine.preferenceID)
            } else {
                defaults.set(data,forKey:localProfile)
            }
        }
        defaults.set(route.engine.preferenceID,forKey:selection)
    }

    func forget(_ engine:Engine) throws {
        switch engine {
        case .apple: return
        case .ollama: defaults.removeObject(forKey:localProfile)
        case .deepL,.chat: try keychain.write(nil,account:engine.preferenceID)
        }
        if active == engine { defaults.removeObject(forKey:selection) }
    }
}

// A sheet owns independent drafts. Switching tabs never commits edits, and
// cancelling the sheet discards only the edits made since it was opened.
struct EngineDrafts {
    private(set) var engine: Engine
    private var saved: [Engine:EngineProfile]
    private var edits: [Engine:EngineProfile] = [:]

    init(current:TranslationRoute) {
        engine = current.engine
        saved = engine == .apple ? [:] : [engine:EngineProfile(current)]
    }

    var hasSavedProfile: Bool { saved[engine] != nil }

    mutating func clearCurrent() {
        saved[engine] = nil
        edits[engine] = EngineProfile()
    }

    subscript(_ engine:Engine) -> EngineProfile {
        get { edits[engine] ?? saved[engine] ?? EngineProfile() }
        set { edits[engine] = newValue }
    }

    mutating func select(_ next:Engine, from preferences:EnginePreferences) throws {
        if saved[next] == nil && edits[next] == nil {
            saved[next] = try preferences.load(next)
        }
        engine = next
    }

    func previousEndpoint(for route:TranslationRoute) -> String? {
        guard route.engine == .chat, let original = saved[.chat],
              original.key == route.key, original.endpoint != route.url?.absoluteString else { return nil }
        return original.endpoint
    }
}
