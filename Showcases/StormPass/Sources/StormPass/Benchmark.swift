import AdaEngine

@_spi(Internal) import AdaRender

import Foundation

import Math

import Synchronization

// Observe the queue after present(), so submitted frames are never counted as completed frames.

extension Duration {
    var secondsValue: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
struct Run {
    let rate: Double
    let median: Double
    let p99: Double
    let worst: Double
    let hitchTime: Double

    init?(intervals: [Double], seconds: Double) {
        guard seconds > 0, seconds.isFinite, !intervals.isEmpty else { return nil }
        let sorted = intervals.sorted()
        rate = Double(sorted.count) / seconds
        median = (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) * 0.5
        p99 = sorted[Int(ceil(Double(sorted.count) * 0.99)) - 1]
        let peak = sorted[sorted.count - 1]
        worst = peak
        hitchTime = intervals.prefix(while: { $0 != peak }).reduce(0, +)
    }
}
@MainActor
struct NativeTarget {
    let app: AppWorlds
    let film: Film
    let texture: RenderTexture
    let device: any RenderDevice

    init(_ options: Options) async throws {
        let scene = Film(shot: options.shot)
        let world = World(name: "Storm Pass")
        let worlds = AppWorlds(main: world)
        let schedule = SchedulerName(rawValue: "Shot")
        world.addSchedulers(schedule, .startup, .preUpdate, .update, .postUpdate)
        worlds.updateScheduler = schedule
        worlds.addSystem(DefaultSchedulerRunner.self, on: schedule)
        worlds.insertResource(DefaultSchedulerOrder(order: [.preUpdate, .update, .postUpdate]))
        worlds.insertResource(OffscreenRenderWorld())
            .insertResource(PrimaryWindowId(windowId: RID()))
            .addPlugin(EventsPlugin())
        scene.configure(worlds)
        try await worlds.build()
        worlds.getSubworldBuilder(by: .renderWorld)?.insertResource(RenderPipelining(isEnabled: true))
        let color = RenderTexture(size: options.size, scaleFactor: 1, format: .bgra8)
        scene.prepare(world, target: color)
        guard let renderer = unsafe RenderEngine.shared, renderer.type == .saga else {
            throw StormError.unavailable("Requires SAGA")
        }
        device = renderer.renderDevice
        app = worlds
        film = scene
        texture = color
    }

    private func read() async throws -> Data {
        try await app.waitForPipelinedUpdates()
        try film.status.validate()
        guard let frame = try await device.readImage(from: texture), frame.format == .bgra8,
            frame.width == texture.size.width, frame.height == texture.size.height,
            frame.data.count == frame.width * frame.height * 4
        else {
            throw StormError.unavailable("No complete BGRA frame")
        }
        return frame.data
    }

    private func render(_ seconds: Double) async throws {
        film.move(Float(seconds))
        try await app.update()
        if film.status.failed { try film.status.validate() }
    }

    func run(_ options: Options) async throws {
        let shot = options.shot
        let first = options.mode == "--still" ? options.time : shot.start
        for _ in 0..<12 { try await render(first) }
        let warm = try await read()
        guard warm[0] != warm[warm.count / 2] || warm[4] != warm[warm.count - 4] else {
            throw StormError.unavailable("Empty frame after warmup. Check SAGA shader and render graph diagnostics.")
        }
        if let file = options.url {
            if options.mode == "--still" {
                try warm.write(to: file, options: .withoutOverwriting)
                return
            }
            guard !FileManager.default.fileExists(atPath: file.path) else { throw CocoaError(.fileWriteFileExists) }
            let partial = file.appendingPathExtension("partial")
            try Data().write(to: partial, options: .withoutOverwriting)
            let out = try FileHandle(forWritingTo: partial)
            defer { try? out.close() }
            for index in 0..<Int(shot.duration * 30) {
                try await render(shot.start + Double(index) / 30)
                let data = try await read()
                try out.write(contentsOf: data)
            }
            try out.close()
            try FileManager.default.moveItem(at: partial, to: file)
            return
        }
        if options.mode == "--profile" {
            let metrics = Render3DPerformanceMetrics(warmupSamples: 30)
            app.getSubworldBuilder(by: .renderWorld)?.main.insertResource(metrics)
            for i in 0..<210 {
                try await render(shot.start + Double(i) * shot.duration / 210)
            }
            _ = try await read()
            print(metrics.report())
            return
        }
        print("Native SAGA offscreen \(texture.size.width)x\(texture.size.height) \(shot.rawValue), FXAA, full-size shading")
        print(ProcessInfo.processInfo.operatingSystemVersionString)
        var rates: [Double] = []
        for round in 0...3 {
            let (retired, token) = AsyncStream<Void>.makeStream()
            var ready = retired.makeAsyncIterator()
            var intervals: [Double] = []
            intervals.reserveCapacity(30000)
            let start = ContinuousClock.now
            var previous = start
            repeat {
                let elapsed = start.duration(to: previous).secondsValue
                try await render(shot.start + elapsed)
                // Keep at most three frames queued, even when the CPU outruns a 4K target.
                try await app.waitForPipelinedUpdates()
                let fence = device.createCommandQueue().makeCommandBuffer()
                fence.addCompletedHandler { token.yield(()) }
                fence.commit()
                if intervals.count >= 2 { _ = await ready.next() }
                let end = ContinuousClock.now
                intervals.append(previous.duration(to: end).secondsValue)
                previous = end
            } while start.duration(to: previous).secondsValue < shot.duration
            _ = try await read()
            token.finish()
            let seconds = start.duration(to: .now).secondsValue
            guard let run = Run(intervals: intervals, seconds: seconds) else { throw StormError.unavailable("Invalid timing") }
            if round == 0 { continue }
            rates.append(run.rate)
            print(
                String(
                    format: "Run %d, %d frames in %.3f s incl. drain, %.2f FPS, CPU intervals ms median %.3f p99 %.3f max %.3f at %.3f s",
                    round, intervals.count, seconds, run.rate, run.median * 1000, run.p99 * 1000, run.worst * 1000, run.hitchTime))
        }
        print("Median offscreen FPS \(rates.sorted()[1])")
    }
}
final class PresentationMeter: Resource, Sendable {
    private struct Samples: Sendable {
        var last: ContinuousClock.Instant?
        var intervals: [Double] = []
        var rates: [Double] = []
        var cut: Int?
        var invalid = false
        var done = false
    }

    private let samples = Mutex(Samples())
    private let size: SizeInt
    private let shot: Shot
    private let status: RenderStatus

    init(_ options: Options, status: RenderStatus) {
        self.status = status
        size = options.size
        shot = options.shot
    }

    var finished: Bool { samples.withLock { $0.done } }

    func retire(size actual: SizeInt, boundary: Bool, crossing: Bool) {
        samples.withLock { state in
            guard !state.done && !status.failed else { return }
            let now = ContinuousClock.now
            if let last = state.last {
                if actual != size {
                    status.fail(
                        "Invalid presentation. Requested \(size), drawable \(String(describing: actual)). Check scaling, resize or minimisation.")
                    state.done = true
                    return
                }
                let interval = last.duration(to: now).secondsValue
                state.intervals.append(interval)
                if crossing { state.cut = state.intervals.count }
                state.last = now
                if interval > 1 { state.invalid = true }
            }
            guard boundary else { return }
            if state.last != nil {
                let elapsed = state.intervals.reduce(0, +)
                guard !state.invalid, abs(elapsed - shot.duration) < shot.duration * 0.02, shot != .full || state.cut != nil,
                    let run = Run(intervals: state.intervals, seconds: elapsed)
                else {
                    status.fail("Invalid or interrupted presentation run")
                    state.done = true
                    return
                }
                state.rates.append(run.rate)
                if shot == .full, let cut = state.cut {
                    for segment in [Shot.aerial, Shot.chase] {
                        let times = Array(segment == .aerial ? state.intervals[..<cut] : state.intervals[cut...])
                        let duration = times.reduce(0, +)
                        if let part = Run(intervals: times, seconds: duration) {
                            print(
                                String(
                                    format: "%@ %d, %d completions %.3f s %.2f FPS, median %.3f ms p99 %.3f ms max %.3f ms at %.3f s",
                                    segment.rawValue, state.rates.count, times.count, duration, part.rate, part.median * 1000, part.p99 * 1000,
                                    part.worst * 1000, part.hitchTime))
                        }
                    }
                }
                print(
                    String(
                        format: "Presented %d, %d completions %.3f s %.2f FPS, median %.3f ms p99 %.3f ms max %.3f ms at %.3f s",
                        state.rates.count, state.intervals.count, elapsed, run.rate, run.median * 1000, run.p99 * 1000, run.worst * 1000,
                        run.hitchTime))
                if state.rates.count == 3 {
                    print(
                        "Median \(shot.rawValue) \(size.width)x\(size.height) presentation queue FPS \(state.rates.sorted()[1]). Verify uncapped mode in the platform log."
                    )
                    state.done = true
                }
            }
            state.last = now
            state.cut = nil
            state.intervals.removeAll(keepingCapacity: true)
        }
    }
}
private final class PreviousFrame: Sendable {
    let time = Mutex<Float>(-1)
}
struct PresentationSystem: System {
    @Res<RenderStatus> private var status
    @Res<PresentationMeter> private var meter
    @Res<WindowSurfaces> private var surfaces
    @Res<RenderDeviceHandler> private var device
    @Res<ExtractedEnvironment3D> private var environments
    private let previous = PreviousFrame()
    var queries: SystemQueries { SystemQueries(queries: [_status, _meter, _surfaces, _device, _environments]) }

    init(world _: World) {}

    @concurrent
    func update(context: UpdateContext) async {
        if meter.finished && !status.failed {
            await Application.shared.terminate()
            return
        }
        guard status.ready, let time = environments.environments.values.first?.atmosphere.clouds.time else { return }
        guard let actual = surfaces.windows.lazy.compactMap({ $0.currentDrawable?.texture.size }).first else { return }
        let (boundary, crossing) = previous.time.withLock { old in
            defer { old = time }
            return (time < old, old < 15 && time >= 15)
        }
        let completion = device.renderDevice.createCommandQueue().makeCommandBuffer()
        let recorder = meter
        completion.addCompletedHandler { recorder.retire(size: actual, boundary: boundary, crossing: crossing) }
        completion.commit()
    }
}
