import AdaApp
@testable import AdaECS
@_spi(Internal) import AdaInput
import AdaScriptCompilerCore
@testable import AdaScripting
import Testing

#if canImport(GravityAOT)
import GravityAOT
#endif

@MainActor
@Suite("AdaScript scroll API", .serialized)
struct ScrollInputTests {
    @Test func scrollReturnsVectorAndChecksFilterTypes() throws {
        let input = AdaScriptTypeEnvironment.standard.members["Input"]
        let member = try #require(input?["getScrollDelta"])
        #expect(member.type == .named("Vector2"))
        #expect(member.callable?.parameters == [.bool, .bool])
        #expect(member.insertText == "getScrollDelta()")
    }

    private func enqueueScroll(in world: World) {
        let input = world.getRefResource(Input.self)
        for shifted in [false, true] {
            var gesture = MouseEvent(
                window: .empty,
                button: .scrollWheel,
                scrollDelta: shifted ? [-2, 0.5] : [1, 2],
                mousePosition: .zero,
                phase: .changed,
                modifierKeys: shifted ? .shift : [],
                time: 0
            )
            gesture.hasPreciseScrollingDeltas = true
            input.wrappedValue.receiveEvent(gesture)
        }
        let wheel = MouseEvent(window: .empty, button: .scrollWheel, scrollDelta: [0, 3], mousePosition: .zero, phase: .changed, modifierKeys: [], time: 0)
        input.wrappedValue.receiveEvent(wheel)
    }

    @Test func scrollVectorsReachTheScriptAndReset() async throws {
        ScrollProbe.registerComponent()
        let plugin = try AdaScriptPlugin(source: """
        @system(id: "scroll-reader")
        class ScrollReader {
            @res var input: Input;
            @query(ScrollProbe) var probes;
            func update(context) {
                var total = input.getScrollDelta();
                var pan = input.getScrollDelta(true, false);
                var zoom = input.getScrollDelta(true, true);
                var wheel = input.getScrollDelta(false, false);
                var panX = pan[0];
                var panY = pan[1];
                var zoomDelta = zoom[1] + wheel[1];
                for (var row in probes) {
                    row.scrollProbe.totalX = total[0];
                    row.scrollProbe.totalY = total[1];
                    row.scrollProbe.panX = panX;
                    row.scrollProbe.panY = panY;
                    row.scrollProbe.zoom = zoomDelta;
                }
            }
        }
        """, name: "ScrollReader")
        let world = World()
        let app = AppWorlds(main: world)
        InputPlugin(actions: []).setup(in: app)
        plugin.setup(in: app)
        let entity = world.spawn { ScrollProbe() }
        enqueueScroll(in: world)
        for expected in [ScrollProbe(totalX: -1, totalY: 5.5, panX: 1, panY: 2, zoom: 3.5), ScrollProbe()] {
            await world.runScheduler(.preUpdate)
            await world.runScheduler(.update)
            await world.runScheduler(.postUpdate)
            #expect(plugin.diagnostics.isEmpty)
            #expect(world.get(ScrollProbe.self, from: entity.id) == expected)
        }
    }

    #if canImport(GravityAOT)
    @Test func nativeScrollPreservesComponentsAndCallbackLifetime() async throws {
        let world = World()
        let app = AppWorlds(main: world)
        InputPlugin(actions: []).setup(in: app)
        enqueueScroll(in: world)
        await world.runScheduler(.preUpdate)
        let scope = NativeCallbackScope()
        let input = try #require(world.getResource(Input.self))
        let host = NativeInputHost(input: input, scope: scope)
        let total = try host.call("getScrollDelta", arguments: [])
        let gesture = try host.call("getScrollDelta", arguments: [.boolean(true), .boolean(true)])
        #expect(total?.literal == .list([.double(-1), .double(5.5)]))
        #expect(gesture?.literal == .list([.double(-2), .double(0.5)]))
        scope.isActive = false
        #expect(throws: AdaScriptError.self) { try host.call("getScrollDelta", arguments: []) }
    }
    #endif
}

@Component
private struct ScrollProbe: Equatable {
    var totalX: Double = 0.0
    var totalY: Double = 0.0
    var panX: Double = 0.0
    var panY: Double = 0.0
    var zoom: Double = 0.0
}
