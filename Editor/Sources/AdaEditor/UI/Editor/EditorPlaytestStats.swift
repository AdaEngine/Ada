@_spi(AdaEngine) import AdaEngine
import Foundation
import Observation
#if os(macOS)
import Darwin
#elseif os(Linux)
import Glibc
#elseif os(Windows)
import WinSDK
#endif

struct EditorPlaytestCadence {
    struct Sample: Equatable {
        let framesPerSecond: Double
        let frameIntervalMilliseconds: Double
    }

    private var frameTimes: [Double] = []
    private var lastPublished: Double?

    mutating func recordFrame(at time: Double) -> Sample? {
        guard time.isFinite, frameTimes.last.map({ $0 < time }) ?? true else {
            return nil
        }
        frameTimes.append(time)
        guard let start = frameTimes.first, time - start >= 1,
              lastPublished.map({ time - $0 >= 0.25 }) ?? true else {
            return nil
        }
        if let firstRecent = frameTimes.firstIndex(where: { $0 >= time - 1 }), firstRecent > 1 {
            frameTimes.removeFirst(firstRecent - 1)
        }
        guard let first = frameTimes.first else {
            return nil
        }
        let elapsed = time - first
        let intervals = Double(frameTimes.count - 1)
        lastPublished = time
        return Sample(framesPerSecond: intervals / elapsed, frameIntervalMilliseconds: elapsed / intervals * 1_000)
    }
}

@MainActor
@Observable
final class EditorPlaytestStats {
    enum Section: String, CaseIterable {
        case frame = "Frame"
        case scene = "Scene"
        case memory = "Memory"
        case animation = "Animation"
    }

    struct Scene {
        let entities: Int
        let modelAnimators: Int
        let spriteAnimators: Int
        let skinnedMeshes: Int
    }

    struct Snapshot {
        let cadence: EditorPlaytestCadence.Sample
        let renderWidth: Int
        let renderHeight: Int
        let mainSimulationMilliseconds: Double?
        var render: PlaytestRenderMetrics.Snapshot?
        let scene: Scene?
        let residentBytes: UInt64?
        let trackedGPUBytes: Int?
    }

    let renderMetrics = PlaytestRenderMetrics()
    private(set) var isPresented = false
    private(set) var isPaused = false
    private(set) var snapshot: Snapshot?
    var expanded: Set<Section> = [.frame, .scene]

    @ObservationIgnored private var cadence = EditorPlaytestCadence()
    @ObservationIgnored private var lastSceneSample = -Double.infinity
    @ObservationIgnored private var lastScene: Scene?
    @ObservationIgnored private var mainSimulationMilliseconds: Double?
    @ObservationIgnored private var pendingRenderSample: (texture: Texture2D, snapshot: Snapshot)?
    @ObservationIgnored private var lastVisibleSample = -Double.infinity
    @ObservationIgnored private var generation: UInt64 = 0
    @ObservationIgnored private weak var app: AppWorlds?

    func attach(to app: AppWorlds) {
        self.app?.onPlaytestSimulationMeasured = nil
        self.app = app
        resetMeasurements()
        app.main.insertResource(renderMetrics)
        configureProbes()
    }

    func setPresented(_ presented: Bool) {
        guard presented != isPresented else {
            return
        }
        isPresented = presented
        pendingRenderSample = nil
        if !isPaused { resetMeasurements() }
        configureProbes()
    }

    func setPaused(_ paused: Bool) {
        guard paused != isPaused else {
            return
        }
        isPaused = paused
        pendingRenderSample = nil
        if !paused { resetMeasurements() }
        configureProbes()
    }

    func reset() {
        setPresented(false)
        isPaused = false
        resetMeasurements()
        expanded = [.frame, .scene]
        app = nil
    }

    func resetForSceneReplacement() {
        renderMetrics.isEnabled = false
        resetMeasurements()
        configureProbes()
    }

    func prepareFrame(_ texture: Texture2D) -> @MainActor () -> Void {
        guard isPresented, !isPaused else {
            return {}
        }
        let generation = self.generation
        return { [weak self] in
            guard let self, self.generation == generation else {
                return
            }
            self.recordFrame(texture)
        }
    }

    func updateScene(from world: World, at time: Double = Time.absolute) {
        guard isPresented, !isPaused, time - lastSceneSample >= 0.25 else {
            return
        }
        lastSceneSample = time
        var entities = 0
        var models = 0
        var sprites = 0
        var skins = 0
        for entity in world.getEntities() where entity.name != "SceneView_Camera" {
            entities += 1
            if entity.components[ModelAnimation3DComponent.self]?.player.isPlaying == true { models += 1 }
            if let animator = entity.components[SpriteAnimator.self], animator.isPlaying,
               let clip = animator.currentClip,
               animator.animations?.asset?.clips.contains(where: { $0.name == clip }) == true {
                sprites += 1
            }
            if entity.components[SkinnedMesh3DComponent.self] != nil { skins += 1 }
        }
        lastScene = Scene(entities: entities, modelAnimators: models, spriteAnimators: sprites, skinnedMeshes: skins)
    }

    private func recordFrame(_ texture: Texture2D, at time: Double = Time.absolute) {
        guard isPresented, !isPaused else {
            return
        }
        if let pending = pendingRenderSample {
            pendingRenderSample = nil
            // A newer scene image has replaced this published texture. Its old
            // reservation has completed, and SceneView has yet to recycle it.
            var completed = pending.snapshot
            completed.render = renderMetrics.snapshot(for: pending.texture)
            publish(completed, at: time)
        }
        guard let sample = cadence.recordFrame(at: time) else {
            return
        }
        let next = Snapshot(
            cadence: sample,
            renderWidth: texture.width,
            renderHeight: texture.height,
            mainSimulationMilliseconds: mainSimulationMilliseconds,
            render: renderMetrics.snapshot(for: texture),
            scene: lastScene,
            residentBytes: EditorPlaytestProcessMemory.residentBytes(),
            trackedGPUBytes: trackedGPUBytes()
        )
        if next.render != nil {
            publish(next, at: time)
        } else {
            pendingRenderSample = (texture, next)
        }
    }

    private func publish(_ value: Snapshot, at time: Double) {
        guard time - lastVisibleSample >= 0.25 else {
            return
        }
        snapshot = value
        lastVisibleSample = time
    }

    private func trackedGPUBytes() -> Int? {
        guard let held = app?.getSubworldBuilder(by: .renderWorld)?.getResource(Render3DPerformanceMetrics.self)?.memoryBytes,
              !held.isEmpty else {
            return nil
        }
        return held.values.reduce(0, +)
    }

    private func resetMeasurements() {
        generation &+= 1
        cadence = EditorPlaytestCadence()
        lastSceneSample = -.infinity
        lastScene = nil
        mainSimulationMilliseconds = nil
        pendingRenderSample = nil
        lastVisibleSample = -.infinity
        snapshot = nil
    }

    private func configureProbes() {
        let enabled = isPresented && !isPaused && app != nil
        renderMetrics.isEnabled = enabled
        if enabled {
            app?.onPlaytestSimulationMeasured = { [weak self] value in
                self?.mainSimulationMilliseconds = value
            }
        } else {
            app?.onPlaytestSimulationMeasured = nil
        }
    }
}

private enum EditorPlaytestProcessMemory {
    static func residentBytes() -> UInt64? {
        #if os(Windows)
        var counters = PROCESS_MEMORY_COUNTERS()
        counters.cb = DWORD(MemoryLayout<PROCESS_MEMORY_COUNTERS>.size)
        let size = counters.cb
        guard unsafe K32GetProcessMemoryInfo(GetCurrentProcess(), &counters, size) else {
            return nil
        }
        return UInt64(counters.WorkingSetSize)
        #elseif os(macOS)
        var info = mach_task_basic_info()
        let size = MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(size)
        let status = unsafe withUnsafeMutablePointer(to: &info) { pointer in
            unsafe pointer.withMemoryRebound(to: integer_t.self, capacity: size) {
                unsafe task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? UInt64(info.resident_size) : nil
        #elseif os(Linux)
        guard let stat = try? String(contentsOfFile: "/proc/self/statm", encoding: .utf8),
              let residentField = stat.split(whereSeparator: \.isWhitespace).dropFirst().first,
              let resident = UInt64(String(residentField)) else {
            return nil
        }
        let pageSize = getpagesize()
        return pageSize > 0 ? resident * UInt64(pageSize) : nil
        #else
        return nil
        #endif
    }
}
