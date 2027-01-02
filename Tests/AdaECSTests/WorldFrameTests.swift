import AdaECS
import Foundation
import Testing

@Suite("World simulation frames")
struct WorldFrameTests {
    private struct Probe: SystemsGraphExecutor {
        let run: @Sendable (World) async -> Void

        mutating func initialize(_ graph: borrowing SystemsGraph) {}

        mutating func execute(
            _ graph: borrowing SystemsGraph,
            world: World,
            scheduler: SchedulerName
        ) async {
            await run(world)
        }
    }

    private final class Observer: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [WorldFrame] = []
        private var completions = 0

        var visits: [WorldFrame] { lock.withLock { entries } }
        var ends: Int { lock.withLock { completions } }

        func enter(_ world: World) {
            guard let frame = world.currentFrame else {
                Issue.record("Scheduler ran outside its world frame")
                return
            }
            lock.withLock { entries.append(frame) }
            let registered = frame.onEnd(for: self) { [self] in
                lock.withLock { completions += 1 }
            }
            #expect(registered)
        }
    }

    @Test(arguments: [0, 1, 8])
    func nestedSchedulersAndManualRuns(ticks: Int) async throws {
        let world = World()
        let observer = Observer()
        let tick = SchedulerName(rawValue: "physics")
        let probe = Probe { world in observer.enter(world) }
        world.addScheduler(Scheduler(name: tick, graphExecutor: probe))
        world.addScheduler(Scheduler(name: .postUpdate, graphExecutor: probe))
        world.addScheduler(Scheduler(name: .update, graphExecutor: Probe { world in
            observer.enter(world)
            for _ in 0..<ticks { await world.runScheduler(tick, deltaTime: 0) }
            #expect(observer.ends == 0)
            await world.runScheduler(.postUpdate)
        }))
        #expect(world.currentFrame == nil)
        #expect(observer.ends == 0)
        await world.runScheduler(.update, deltaTime: 0)
        #expect(observer.visits.count == ticks + 2)
        let first = try #require(observer.visits.first)
        #expect(observer.visits.allSatisfy { $0 === first })
        #expect(!first.isActive)
        #expect(!first.onEnd(for: observer) { Issue.record("Late handler") })
        #expect(observer.ends == 1)
        await world.runScheduler(tick, deltaTime: 0)
        #expect(observer.ends == 2)
        #expect(observer.visits.last !== first)
        #expect(world.currentFrame == nil)
    }

    @Test func directEntryAndNestedWorld() async throws {
        let world = World()
        let other = World()
        let outer = Observer()
        let inner = Observer()
        var direct = Scheduler(name: .update, graphExecutor: Probe { current in
            outer.enter(current)
            #expect(other.currentFrame == nil)
            await other.runScheduler(.update)
            #expect(inner.ends == 1)
            #expect(outer.ends == 0)
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<8 { group.addTask { outer.enter(current) } }
            }
        })
        other.addScheduler(Scheduler(name: .update, graphExecutor: Probe { nested in
            inner.enter(nested)
            #expect(world.currentFrame === outer.visits.first)
            #expect(world.currentFrame !== nested.currentFrame)
        }))
        await direct.run(world: world)
        #expect(outer.ends == 1)
        #expect(outer.visits.count == 9)
        let first = try #require(outer.visits.first)
        #expect(outer.visits.allSatisfy { $0 === first })
        #expect(inner.visits.first !== first)
    }

    @Test func cancellationStillFinishesAfterJoinedWork() async {
        let world = World()
        let observer = Observer()
        let result = await Task {
            do {
                try await world.withSimulationFrame {
                    observer.enter(world)
                    withUnsafeCurrentTask { $0?.cancel() }
                    try Task.checkCancellation()
                }
                return false
            } catch is CancellationError {
                return true
            } catch {
                return false
            }
        }.value
        #expect(result)
        #expect(observer.ends == 1)
        #expect(observer.visits.first?.isActive == false)
    }
}
