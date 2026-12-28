@testable import AdaApp
@_spi(Scripting) import AdaECS
import AdaInput
import AdaScene
import AdaScriptCompilerCore
@testable import AdaScripting
import Testing

@Suite(.serialized)
struct AdaScriptSteamworksTests {
    @Test func inactiveGameExposesStableSteamworksFallback() {
        let declaration = AdaScriptTypeEnvironment.standard.values["Steamworks"]
        #expect(declaration == .named("Steamworks"))
        guard declaration != nil else {
            return
        }

        do {
            let sources: [AdaScriptSource] = [
                .init(path: "Steamworks.ada", source: """
                @test func unavailableSteamworks() {
                    expectEqual(Steamworks.isAvailable(), false);
                    expectEqual(Steamworks.unlockAchievement("FIRST_CRYSTALS"), "unavailable");
                    expectEqual(Steamworks.achievementStatus("FIRST_CRYSTALS"), "unavailable");
                }
                """),
            ]
            let module = try AdaScriptPlugin(sources: sources, name: "SteamworksFallback", includeTests: true)
            let results = module.runTests()
            #expect(results.count == 1)
            #expect(results.first?.outcome == .passed, "\(results.first?.diagnostics ?? [])")
        } catch {
            Issue.record("The inactive Steamworks API must compile and run: \(error)")
        }
    }

    @MainActor
    @Test(arguments: [
        "var Steamworks = \"existing project\";",
        "var other = [1, 2], Steamworks = \"existing project\";",
    ])
    func anAuthoredGlobalSteamworksKeepsItsOwnValue(declaration: String) throws {
        let sources: [AdaScriptSource] = [
            .init(path: "Project.ada", source: """
            \(declaration)
            @test func authoredSteamworks() {
                expectEqual(Steamworks, "existing project");
            }
            """),
        ]
        let plugin = try AdaScriptPlugin(sources: sources, name: "AuthoredSteamworks", includeTests: true)
        let results = plugin.runTests()
        #expect(results.count == 1)
        #expect(results.first?.outcome == .passed, "\(results.first?.diagnostics ?? [])")
    }

    @Test(arguments: [
        "class Steamworks { var value = 5; }",
        "var other = [1, 2], Steamworks = 5;",
    ])
    func nativePreludeOnlyAddsSteamworksWithoutAnAuthoredGlobal(declaration: String) throws {
        let authored = try AdaScriptNativeSourceBuilder.prepare(
            sources: [.init(path: "Project.ada", source: declaration)],
            constructors: [:]
        )
        let local = try AdaScriptNativeSourceBuilder.prepare(
            sources: [.init(path: "Project.ada", source: "func usesLocal() { var other = 1, Steamworks = 5; return Steamworks; }")],
            constructors: [:]
        )
        let authoredPrelude = try #require(authored.first)
        let localPrelude = try #require(local.first)
        #expect(!authoredPrelude.source.contains("extern var Steamworks;"))
        #expect(localPrelude.source.contains("extern var Steamworks;"))
    }

    @MainActor
    @Test func scriptableObjectCanUseTheUnavailableFallback() async throws {
        let schemas: [AdaScriptObjectSchema] = [
            .init(identifier: "test.steamworks.object", className: "SteamworksObject", version: 1, aliases: [], fields: ["status": .string("")]),
        ]
        let sources: [AdaScriptSource] = [
            .init(path: "Steamworks.ada", source: """
            @scriptable(id: "test.steamworks.object") class SteamworksObject {
                @export var status = "";
                func update(context) { status = Steamworks.achievementStatus("FIRST_CRYSTALS"); }
            }
            """),
        ]
        let catalog = try AdaScriptObjectCatalog(schemas: schemas, sources: sources)
        let descriptor = try #require(catalog.descriptors.first)
        let script = descriptor.make()
        let world = World(name: "Steamworks scriptable")
        let app = AppWorlds(main: world)
        InputPlugin().setup(in: app)
        ScriptableObjectPlugin().setup(in: app)
        world.spawn { ScriptableComponents(scripts: [script]) }
        await world.runScheduler(.update)
        #expect(script.readExportedField("status") == .string("unavailable"))
        #expect(catalog.diagnostics.isEmpty)
    }

    @MainActor
    @Test func waitsForTheCurrentGamesSuccessfulStoreResult() {
        let client = SteamworksAchievementClient()
        let driver = TestSteamworksDriver()
        let session = AdaScriptSteamworksSession(appID: 73, client: client, driver: driver)
        defer { session.shutdown() }
        let now = ContinuousClock.now

        #expect(client.status("FIRST_CRYSTALS") == .idle)
        #expect(client.request("FIRST_CRYSTALS") == .pending)
        #expect(client.request("FIRST_CRYSTALS") == .pending)
        session.pump(at: now)
        #expect(driver.achievementRequests == ["FIRST_CRYSTALS"])
        #expect(driver.storeCount == 1)
        #expect(client.status("FIRST_CRYSTALS") == .pending)

        driver.results = [(74, true)]
        session.pump(at: now)
        #expect(client.status("FIRST_CRYSTALS") == .pending)
        driver.results = [(73, true)]
        session.pump(at: now)
        #expect(client.status("FIRST_CRYSTALS") == .confirmed)
        #expect(client.request("FIRST_CRYSTALS") == .confirmed)
        session.pump(at: now)
        #expect(driver.storeCount == 1)

        #expect(client.request("UNKNOWN_ACHIEVEMENT") == .pending)
        driver.acceptsAchievements = false
        session.pump(at: now)
        #expect(client.status("UNKNOWN_ACHIEVEMENT") == .failed)
        #expect(driver.storeCount == 1)
        session.shutdown()
        session.shutdown()
        #expect(driver.shutdownCount == 1)
        #expect(client.status("FIRST_CRYSTALS") == .unavailable)
    }

    @MainActor
    @Test func anExpiredStoreResultCannotConfirmASecondRequest() {
        let client = SteamworksAchievementClient()
        let driver = TestSteamworksDriver()
        let session = AdaScriptSteamworksSession(appID: 73, client: client, driver: driver)
        defer { session.shutdown() }
        let now = ContinuousClock.now

        #expect(client.request("FIRST_CRYSTALS") == .pending)
        session.pump(at: now)
        #expect(client.request("SECOND_CRYSTALS") == .pending)
        session.pump(at: now + .seconds(16))
        #expect(client.status("FIRST_CRYSTALS") == .failed)
        #expect(client.status("SECOND_CRYSTALS") == .failed)
        #expect(client.request("SECOND_CRYSTALS") == .failed)
        #expect(client.request("DURING_TIMEOUT") == .failed)
        #expect(client.status("DURING_TIMEOUT") == .failed)
        #expect(driver.storeCount == 1)

        driver.results = [(73, true)]
        session.pump(at: now + .seconds(17))
        #expect(client.status("FIRST_CRYSTALS") == .failed)
        #expect(client.request("SECOND_CRYSTALS") == .pending)
        session.pump(at: now + .seconds(18))
        #expect(driver.storeCount == 2)
        #expect(client.status("SECOND_CRYSTALS") == .pending)
        driver.results = [(73, false)]
        session.pump(at: now + .seconds(19))
        #expect(client.status("SECOND_CRYSTALS") == .failed)
    }
}

@MainActor
private final class TestSteamworksDriver: SteamworksGameDriver {
    var achievementRequests: [String] = []
    var acceptsAchievements = true
    var results: [(UInt64, Bool)] = []
    var storeCount = 0
    var shutdownCount = 0

    func setAchievement(_ name: String) -> Bool {
        achievementRequests.append(name)
        return acceptsAchievements
    }

    func storeStats() -> Bool {
        storeCount += 1
        return true
    }

    func dispatchStatsResults(_ receive: (UInt64, Bool) -> Void) {
        for (gameID, succeeded) in results { receive(gameID, succeeded) }
        results.removeAll()
    }

    func shutdown() {
        shutdownCount += 1
    }
}
