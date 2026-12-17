@_spi(AdaEngine) import AdaEngine
import Testing

@testable import AdaEditor

@MainActor
@Suite("Studio playtest tools")
struct EditorPlaytestToolsTests {
    @Test("Ending Play returns a reused player to Input")
    func finishesInInputMode() {
        let controls = EditorGameWindowControls(projectSize: Size(width: 1280, height: 720))
        controls.inputEnabled = false
        #expect(!controls.inputEnabled)

        controls.finish()

        #expect(controls.inputEnabled)
    }

    @Test("Custom size rejects fractional window dimensions")
    func rejectsFractionalSize() {
        let projectSize = Size(width: 1280, height: 720)
        #expect(EditorGameWindowSize.custom.size(projectSize: projectSize, customWidth: "640.5", customHeight: "480") == nil)
    }

    @Test("Stats measure published game frames and cap updates at four per second")
    func publishedFrameCadence() throws {
        var cadence = EditorPlaytestCadence()
        for index in 0..<8 {
            #expect(cadence.recordFrame(at: Double(index) / 8) == nil)
        }
        let measured = cadence.recordFrame(at: 1)
        let first = try #require(measured)
        #expect(first.framesPerSecond == 8)
        #expect(first.frameIntervalMilliseconds == 125)
        #expect(cadence.recordFrame(at: 1) == nil)
        #expect(cadence.recordFrame(at: 1.125) == nil)
        #expect(cadence.recordFrame(at: 1.25) == first)
    }

    @Test("Input and selection modes are mutually exclusive")
    func changesModeWithoutClearingIndicatorPreference() {
        let controls = EditorGameWindowControls(projectSize: .zero)
        controls.setInputMode(.twoD)
        controls.showsSelectionIndicator = false
        #expect(!controls.inputEnabled)
        #expect(controls.inputMode == .twoD)
        controls.setInputMode(.threeD)
        #expect(controls.inputMode == .threeD)
        controls.setInputMode(.input)
        #expect(controls.inputEnabled)
        #expect(!controls.showsSelectionIndicator)
    }

    @Test("Replacing the scene clears the live selection before the next refresh")
    func clearsSelectionOnSceneReplacement() throws {
        let world = World(name: "Playtest replacement")
        let runtime = AppWorlds(main: world)
        let navigator = SceneNavigator(world: world)
        world.insertResource(navigator)
        let first = Scene(name: "First")
        _ = first.world.spawn("Old object")
        navigator.installInitialScene(first) { Scene(name: "First") }
        let controls = EditorGameWindowControls(projectSize: .zero)
        controls.attach(world: world)
        controls.attachPlaytest(to: runtime)
        controls.refresh()
        let old = try #require(world.getEntities().first(where: { $0.name == "Old object" }))
        controls.inspection.select(old.id)
        #expect(controls.inspection.selectedID == old.id)

        navigator.installInitialScene(Scene(name: "Second")) { Scene(name: "Second") }

        #expect(controls.inspection.selectedID == nil)
    }
}
