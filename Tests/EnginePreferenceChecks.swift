import Foundation

private final class TestKeychain: EngineKeychain {
    var items: [String:Data] = [:]
    var locked = false
    func read(_ account:String) throws -> Data? {
        guard !locked else { throw EngineError.keychain }
        return items[account]
    }
    func write(_ data:Data?, account:String) throws {
        guard !locked else { throw EngineError.keychain }
        items[account] = data
    }
}

extension Checks {
    @MainActor static func enginePreferenceChecks() throws {
        let domain = "test.lenslate.engines."+UUID().uuidString
        let defaults = UserDefaults(suiteName:domain)!
        defer { defaults.removePersistentDomain(forName:domain) }
        let vault = TestKeychain()
        @MainActor func launch() -> AppModel {
            let model = AppModel(defaults:defaults,keychain:vault)
            model.languageStatus = { _ in .supported }
            return model
        }
        let app = launch()
        let original = "https://first.example.org/v1/chat"
        let changed = "https://second.example.org/v1/chat"
        var drafts = EngineDrafts(current:app.route)
        try drafts.select(.chat,from:app.engines)
        drafts[.chat].endpoint = original
        drafts[.chat].model = "custom-1"
        drafts[.chat].key = "custom-test-token"
        drafts[.chat].preview = false
        try drafts.select(.deepL,from:app.engines)
        assert(drafts[.deepL].key.isEmpty && drafts[.deepL].preview)
        drafts[.deepL].key = "deepl-test-token:fx"
        try drafts.select(.ollama,from:app.engines)
        assert(drafts[.ollama].model.isEmpty && drafts[.ollama].key.isEmpty)
        drafts[.ollama].model = "local:7b"
        try drafts.select(.apple,from:app.engines)
        try drafts.select(.chat,from:app.engines)
        assert(drafts[.chat].model == "custom-1" && !drafts[.chat].preview)
        assert(drafts[.chat].key == "custom-test-token" && drafts[.chat].endpoint == original)
        assert(vault.items.isEmpty && launch().route.engine == .apple)

        for engine in [Engine.chat,.deepL,.ollama,.apple] {
            let route = try drafts[engine].route(for:engine,direction:app.direction)
            try app.enable(route)
            let restored = launch()
            assert(restored.route.engine == engine && restored.route.url == route.url)
            assert(EngineProfile(restored.route) == EngineProfile(route))
            if engine != .apple { assert(!restored.languages.isEmpty) }
        }
        assert(vault.items.count == 2)
        let bytes = try PropertyListSerialization.data(fromPropertyList:defaults.persistentDomain(forName:domain)!,
                                                       format:.binary,options:0)
        for value in ["custom-test-token","deepl-test-token",original] {
            assert(bytes.range(of:Data(value.utf8)) == nil)
        }

        let reopened = launch()
        var form = EngineDrafts(current:reopened.route)
        for engine in [Engine.deepL,.ollama,.chat] {
            try form.select(engine,from:reopened.engines)
            assert(form.hasSavedProfile && form[engine] == drafts[engine])
        }
        form[.chat].endpoint = ""
        form[.chat].endpoint = changed
        assert(form[.chat].key == "custom-test-token" && form[.chat].model == "custom-1")
        let next = try form[.chat].route(for:.chat,direction:app.direction)
        assert(form.previousEndpoint(for:next) == original)
        form[.chat].key = "replacement-token"
        let replacement = try form[.chat].route(for:.chat,direction:app.direction)
        assert(form.previousEndpoint(for:replacement) == nil)
        assert((try? app.engines.load(.chat)) == drafts[.chat])

        vault.locked = true
        do { try app.enable(next); assertionFailure("Saved despite a locked keychain") }
        catch EngineError.keychain {}
        assert(app.route.engine == .apple && app.engines.active == .apple)
        vault.locked = false
        try app.enable(replacement)
        app.select(.zhJa)
        vault.locked = true
        let fallback = launch()
        assert(fallback.route.engine == .apple && !fallback.engineWarning.isEmpty)
        vault.locked = false
        let recovered = launch()
        assert(recovered.direction == .zhJa && recovered.route.key == "replacement-token")
        assert(recovered.route.url?.absoluteString == changed && recovered.route.model == "custom-1")
        try recovered.forget(.deepL)
        assert(launch().route.engine == .chat && vault.items.count == 1)
        try recovered.forget(.chat)
        form.clearCurrent()
        assert(form[.chat] == EngineProfile() && !form.hasSavedProfile)
        assert(form[.ollama] == drafts[.ollama])
        assert(recovered.route.engine == .apple && launch().route.engine == .apple && vault.items.isEmpty)
        assert((try? recovered.engines.load(.ollama)) == drafts[.ollama])
        try recovered.enable(replacement)
        vault.items[Engine.chat.preferenceID] = Data("malformed".utf8)
        let damaged = launch()
        assert(damaged.route.engine == .apple && !damaged.engineWarning.isEmpty)
        var repair = EngineDrafts(current:damaged.route)
        try repair.select(.chat,from:damaged.engines)
        assert(!repair.hasSavedProfile)
        try damaged.enable(replacement)
        assert(launch().route.key == replacement.key && damaged.engineWarning.isEmpty)
        print("Engine settings passed: independent drafts, edits, restart, keychain failure, recovery and deletion")
    }
}
