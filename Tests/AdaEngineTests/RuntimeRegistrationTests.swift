@testable import AdaApp
import AdaEngine
import Testing

@MainActor
struct RuntimeRegistrationTests {
    private struct Probe<Tag>: Plugin {
        let value: Int

        func setup(in app: borrowing AppWorlds) {}
    }

    @Test
    func pluginReplacementRetainsOrderAndGenericIdentity() {
        let original = DefaultPlugins()
            .set(Probe<Int>(value: 1))
            .set(Probe<String>(value: 2))
        let changed = original.set(Probe<Int>(value: 3))
        let app = AppWorlds(main: World())
        changed.setup(in: app)
        let additions = app.plugins.suffix(2)
        #expect((additions.first as? Probe<Int>)?.value == 3)
        #expect((additions.last as? Probe<String>)?.value == 2)
        #expect(app.plugins.compactMap { $0 as? Probe<Int> }.count == 1)
        #expect(Probe<Int>(value: 0).pluginIdentifier == String(reflecting: Probe<Int>.self))

        let filtered = AppWorlds(main: World())
        original.disable(Probe<String>.self).setup(in: filtered)
        #expect(filtered.plugins.compactMap { $0 as? Probe<Int> }.map(\.value) == [1])
        #expect(filtered.plugins.allSatisfy { !($0 is Probe<String>) })
    }

    @Test
    func registeredAssetNamesMatchExistingProjectKeys() {
        AssetsManager.registerAssetType(ParticleEffect.self)
        let registered = AssetsManager.getAssetType(for: String(reflecting: ParticleEffect.self))
        #expect(registered == ParticleEffect.self)
        #expect(AssetsManager.getAssetType(named: "ParticleEffect") == ParticleEffect.self)
    }
}
