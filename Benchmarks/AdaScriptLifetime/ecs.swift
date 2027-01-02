// Real ECS hosts for the lifetime benchmark. Verification and CSV serialization
// are deliberately outside each scheduler and replacement interval.
import AdaApp
@_spi(Scripting) import AdaECS
import AdaScene
@_spi(Scripting) import AdaScripting
import CGravity
import Foundation
import GravityAOT
import LifetimeModules
import Synchronization
import WinSDK

// Old binaries have no regional counters. A concrete property provided
// by either new plugin takes precedence over this protocol default.
private protocol OptionalCounters {}
extension AdaScriptPlugin: OptionalCounters {}
extension AdaScriptNativePlugin: OptionalCounters {}
private extension OptionalCounters {
    var lifetimeStatistics: [String: Int] { [:] }
}

@Component private struct LifetimeActor {
    var key: Int = 0
    var score: Int = 0
    var visits: Int = 0
}

@Component private struct LifetimeTeam {}

private struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private func note(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
}

private func memory(_ point: String) throws {
    var counters = PROCESS_MEMORY_COUNTERS()
    counters.cb = DWORD(MemoryLayout<PROCESS_MEMORY_COUNTERS>.size)
    guard unsafe K32GetProcessMemoryInfo(GetCurrentProcess(), &counters, counters.cb) else {
        throw Failure("Cannot read process memory")
    }
    note("memory,\(point),\(counters.WorkingSetSize),\(counters.PeakWorkingSetSize),\(counters.PagefileUsage),\(counters.PeakPagefileUsage)")
}

private func milliseconds(since start: ContinuousClock.Instant) -> Double {
    let elapsed = start.duration(to: .now).components
    return Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15
}

private let pauses = Mutex<[Double]>([])

// The collector may be called on a scheduler worker. Install from a free
// function so Swift never infers main-actor isolation on the C trampoline.
private func observeGC() {
    gravity_gc_set_statistics_callback { total, _, _, _, _, _, _ in
        pauses.withLock { $0.append(total) }
    }
}

@main
private struct Game {
    @MainActor
    static func main() async {
        do {
            try memory("before")
            try await exercise()
            try memory("after")
        } catch {
            note("error,\(error)")
            exit(1)
        }
    }

    private static func native(_ name: String) throws -> NativeModule {
        let pointer: UnsafePointer<gravity_aot_module>?
        switch name {
        case "legacy": pointer = unsafe legacy_get_module()
        case "reuse": pointer = unsafe reuse_get_module()
        case "frame": pointer = unsafe frame_get_module()
        case "read": pointer = unsafe read_get_module()
        case "scene": pointer = unsafe scene_get_module()
        case "combined": pointer = unsafe combined_get_module()
        case "chunks": pointer = unsafe chunks_get_module()
        default: throw Failure("Unknown case \(name)")
        }
        guard let pointer else { throw Failure("Missing AOT module") }
        note("abi,\(unsafe pointer.pointee.abi_version)")
        return unsafe try NativeModule(module: pointer)
    }

    @MainActor
    private static func exercise() async throws {
        let args = CommandLine.arguments
        guard args.count == 6, let warmup = Int(args[3]), let runs = Int(args[4]),
            ["vm", "aot"].contains(args[1]), runs > 0, warmup >= 0 else {
            throw Failure("Expected backend, case, warmup, sample count and source path")
        }
        let backend = args[1], workload = args[2]
        let script = workload == "swaps" ? "scene" : workload == "stress" ? "combined" : workload
        let count = ["chunks", "read"].contains(script) ? 512 : 120
        let startup = ContinuousClock.now
        LifetimeActor.registerComponent()
        LifetimeTeam.registerComponent()
        let world = World(name: "LifetimeBenchmark")
        let app = AppWorlds(main: world)
        let navigator = SceneNavigator(world: world)
        world.insertResource(navigator)
        world.insertResource(DeltaTime(deltaTime: 0))
        navigator.installInitialScene(Scene(name: "level")) { Scene(name: "level") }
        let replacements = Mutex<Int>(0)
        navigator.onSceneWillReplace { replacements.withLock { $0 += 1 } }
        let module = backend == "aot" ? try native(script) : nil
        let vm = try module == nil ? AdaScriptPlugin(source: String(contentsOfFile: args[5], encoding: .utf8), name: "Lifetime") : nil
        let compiled = try module.map { try AdaScriptNativePlugin(module: $0, name: "Lifetime") }
        vm?.setup(in: app)
        compiled?.setup(in: app)
        func counters(_ phase: String) {
            let stats = vm?.lifetimeStatistics ?? compiled?.lifetimeStatistics ?? [:]
            for (key, value) in stats.sorted(by: { $0.key < $1.key }) {
                note("region,\(phase),\(key),\(value)")
            }
        }
        defer {
            vm?.destroy(for: app)
            compiled?.destroy(for: app)
            counters("after")
            world.removeResource(SceneNavigator.self)
            gravity_gc_set_statistics_callback(nil)
        }
        func diagnostics() -> [String] { vm?.diagnostics ?? compiled?.diagnostics ?? ["missing backend"] }
        guard diagnostics().isEmpty else { throw Failure(diagnostics().joined(separator: "\n")) }
        var ids: [Entity.ID] = []
        for key in 1...count {
            let entity: Entity
            if key.isMultiple(of: 2) {
                entity = world.spawn { LifetimeActor(key: key); LifetimeTeam() }
            } else {
                entity = world.spawn { LifetimeActor(key: key) }
            }
            ids.append(entity.id)
        }
        world.flush()
        guard Set(ids).count == count else { throw Failure("Duplicate entity") }
        let groups = world.archetypes.archetypes.map { $0.chunks.getComponentTicksSlices(for: LifetimeActor.self).count }.filter { $0 > 0 }
        guard groups.count == 2, count < 500 || (groups.min() ?? 0) >= 2 else { throw Failure("Unexpected chunk layout \(groups)") }
        note("startup_ms,\(milliseconds(since: startup)),groups,\(groups)")
        if backend == "vm" {
            observeGC()
        }
        var offset = 0, age = 0, installed = 0
        let gain = script == "combined" ? 2 : 1
        let extra = ["frame", "chunks", "combined", "reuse"].contains(script) ? 1 : 0
        print("backend,case,index,result,work,ms,collections,gc_ms,ticks,installs,replace_ms,tick_sum,pauses")
        for sample in (1 - warmup)...runs {
            if workload == "swaps", sample == 2 {
                try await rejectLoads(navigator)
            }
            let interval = workload == "stress" ? 100 : 10
            let replace = ["swaps", "stress"].contains(workload) && sample > 0 && sample.isMultiple(of: interval)
            var replacementMS = 0.0
            if replace {
                let fresh = Scene(name: "level")
                let start = ContinuousClock.now
                navigator.installInitialScene(fresh) { Scene(name: "level") }
                replacementMS = milliseconds(since: start)
                installed += 1
                age = 0
            }
            guard replacements.withLock({ $0 }) == installed else { throw Failure("Unexpected scene retirement") }
            let step: Float = replace ? 1 : 0
            world.insertResource(DeltaTime(deltaTime: step))
            let tick = world.incrementChangeTick()
            pauses.withLock { $0.removeAll(keepingCapacity: true) }
            let start = ContinuousClock.now
            await world.runScheduler(.update, deltaTime: step)
            let elapsed = milliseconds(since: start)
            let errors = diagnostics()
            if !errors.isEmpty {
                if workload == "stress", backend == "aot", errors.count == 1, errors[0].contains("Native module allocation limit exceeded") {
                    note("limit,\(sample),\(errors[0])")
                    break
                }
                throw Failure("At \(sample) \(errors)")
            }
            let iteration = sample + warmup
            let ticks = [0, 1, 2, 8][(iteration - 1) % 4]
            age += 1
            offset += ticks + extra + (["scene", "combined"].contains(script) ? age : 0)
            var checksum = 0
            for (index, id) in ids.enumerated() {
                let key = index + 1
                let expected = gain * (iteration * key + offset)
                guard let actor = world.get(LifetimeActor.self, from: id), actor.key == key,
                      actor.visits == iteration, actor.score == expected else {
                    throw Failure("At \(iteration) actor \(key) expected \(expected), got \(String(describing: world.get(LifetimeActor.self, from: id)))")
                }
                checksum += actor.score
            }
            var tickSum = 0, observed = 0
            for group in world.archetypes.archetypes {
                for slice in group.chunks.getComponentTicksSlices(for: LifetimeActor.self) {
                    for changed in unsafe slice.changed {
                        guard changed.value > tick.value else { throw Failure("Missed write at \(iteration), tick \(changed.value), last \(tick.value)") }
                        tickSum += changed.value
                        observed += 1
                    }
                }
            }
            guard observed == count else { throw Failure("Missing ticks \(observed)") }
            let gc = pauses.withLock { $0 }
            let details = gc.map { String($0) }.joined(separator: "|")
            print("\(backend),\(workload),\(sample),\(checksum),\(count),\(elapsed),\(gc.count),\(gc.reduce(0, +)),\(ticks),\(installed),\(replacementMS),\(tickSum),\(details)")
        }
        if let module {
            let mirror = Mirror(reflecting: module)
            let bytes = mirror.descendant("allocatedBytes") as? Int
            let calls = (unsafe mirror.descendant("allocations") as? [UnsafeMutableRawPointer])?.count
            note("native_storage,\(bytes ?? -1),\(calls ?? -1)")
        }
        counters("active")
        try memory("active")
    }

    @MainActor
    private static func rejectLoads(_ navigator: SceneNavigator) async throws {
        navigator.setSceneLoader { name in
            if name == "rejected" { throw Failure("deliberate failed load") }
            return Scene(name: "superseded")
        }
        navigator.requestReplaceScene(with: "superseded")
        navigator.requestReplaceScene(with: "rejected")
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while navigator.lastError == nil, ContinuousClock.now < deadline { await Task.yield() }
        guard navigator.lastError != nil, navigator.loadingProgress.stage == "failed" else {
            throw Failure("The negative scene request did not fail")
        }
        note("requests,superseded,failed")
    }
}
