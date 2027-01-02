import AdaECS
import Foundation
import Testing
#if os(Windows)
    @testable import AdaPlatform
#endif
@testable import AdaEngine

@MainActor
struct WindowGroupFramePacingTests {
    #if os(Windows)
        @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_WINDOWS_FRAME_TIMING"] == "1"))
        func shortFrameWaitsDoNotLoseARefreshInterval() async throws {
            let wake = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
            var iterator = wake.stream.makeAsyncIterator()
            let timer = WindowsFrameTimer(wake: wake.continuation)
            defer {
                timer.close()
                wake.continuation.finish()
            }
            let timeout = Task {
                try await Task.sleep(for: .seconds(3))
                wake.continuation.finish()
            }
            defer { timeout.cancel() }
            var waits = [Duration]()
            for _ in 0..<31 {
                let start = ContinuousClock.now
                let deadline = start + .milliseconds(1)
                repeat {
                    timer.arm(until: deadline)
                    let signal: Void? = await iterator.next(isolation: MainActor.shared)
                    timer.disarm()
                    try #require(signal != nil)
                } while ContinuousClock.now < deadline
                waits.append(start.duration(to: .now))
            }
            let median = waits.sorted()[waits.count / 2]
            print("Windows frame timer median for a 1 ms wait", median)
            #expect(median < .milliseconds(8), "A short Windows frame wait lost most of a refresh interval")
        }
    #endif

    @Test
    func adaptiveUIRestoresInteractionRateAndCapsThermalPressure() throws {
        let pacing = ApplicationFramePacing.adaptiveUI()
        #expect(pacing.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120) == 30...120)
        #expect(pacing.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120, isIdle: true) == 30...60)
        #expect(pacing.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120, thermalState: .fair) == 30...60)
        #expect(pacing.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120, thermalState: .serious) == 30...30)
        #expect(pacing.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120, thermalState: .critical) == 15...15)
        let decoded = try JSONDecoder().decode(ApplicationFramePacing.self, from: JSONEncoder().encode(pacing))
        #expect(decoded.idleMaximumFramesPerSecond == 60)
        #expect(decoded.adaptsToThermalState)
        #expect(ApplicationFramePacing(maximumFramesPerSecond: 60)
            .resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120, isIdle: true, thermalState: .critical) == 30...60)
    }

    @Test
    func backgroundEditorCapDoesNotLimitThePlayer() {
        let editor = ApplicationFramePacing(maximumFramesPerSecond: 120, minimumFramesPerSecond: 120, idleMaximumFramesPerSecond: 30)
        let player = ApplicationFramePacing(maximumFramesPerSecond: 120, synchronizesWithDisplayRefreshRate: true, minimumFramesPerSecond: 120)
        #expect(editor.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120, isIdle: true) == 30...30)
        #expect(editor.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120) == 120...120)
        #expect(player.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120, isIdle: true) == 120...120)
        #expect(player.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 60) == 60...60)
    }

    @Test
    func nativeUIWindowLeavesTheProjectUpscalingModeAlone() throws {
        func windowCamera(native: Bool) throws -> Camera {
            let app = AppWorlds(main: World())
            WindowGroupPlugin(content: EmptyView(), usesNativeWindowResolution: native).setup(in: app)
            app.main.flush()
            return try #require(app.main.getEntities().compactMap { $0.components[Camera.self] }.first)
        }

        let projectMode = RenderUpscalingMode.spatial(renderScale: 0.75)
        let host = try windowCamera(native: true)
        let regular = try windowCamera(native: false)
        #expect(host.resolvedUpscaling(default: projectMode) == .disabled)
        #expect(regular.resolvedUpscaling(default: projectMode) == projectMode)
        #expect(Camera().resolvedUpscaling(default: projectMode) == projectMode)
    }

    @Test
    func windowGroupInstallsFramePacing() {
        let appWorlds = AppWorlds(main: World())

        WindowGroupPlugin(content: EmptyView()).setup(in: appWorlds)

        #expect(appWorlds.getResource(ApplicationFramePacing.self)?.maximumFramesPerSecond == 60)
        #expect(appWorlds.getResource(ApplicationFramePacing.self)?.synchronizesWithDisplayRefreshRate == true)
    }

    @Test
    func windowGroupKeepsExistingFramePacing() {
        let appWorlds = AppWorlds(main: World())
        appWorlds.insertResource(ApplicationFramePacing(maximumFramesPerSecond: 30))

        WindowGroupPlugin(content: EmptyView()).setup(in: appWorlds)

        #expect(appWorlds.getResource(ApplicationFramePacing.self)?.maximumFramesPerSecond == 30)
        #expect(appWorlds.getResource(ApplicationFramePacing.self)?.synchronizesWithDisplayRefreshRate == false)
    }

    @Test
    func displaySynchronizedPacingUsesDisplayMaximum() {
        let framePacing = ApplicationFramePacing.displaySynchronized()

        #expect(framePacing.resolvedMaximumFramesPerSecond(forDisplayMaximumFramesPerSecond: 120) == 120)
        #expect(framePacing.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120) == 30...120)
    }

    @Test
    func explicitPacingRespectsConfiguredAndDisplayLimits() {
        let framePacing = ApplicationFramePacing(maximumFramesPerSecond: 60)

        #expect(framePacing.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120) == 30...60)
        #expect(framePacing.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 24) == 24...24)
    }

    @Test
    func legacyFramePacingPayloadKeepsFixedRateBehavior() throws {
        let data = Data(#"{"maximumFramesPerSecond":30}"#.utf8)
        let framePacing = try JSONDecoder().decode(ApplicationFramePacing.self, from: data)

        #expect(framePacing.maximumFramesPerSecond == 30)
        #expect(framePacing.synchronizesWithDisplayRefreshRate == false)
        #expect(framePacing.minimumFramesPerSecond == nil)
    }

    @Test
    func requested120HzKeepsTheDisplayLimitAndSurvivesWindowGroupSetup() {
        let appWorlds = AppWorlds(main: World())
        let pacing = ApplicationFramePacing(maximumFramesPerSecond: 120, minimumFramesPerSecond: 120)
        appWorlds.insertResource(pacing)
        WindowGroupPlugin(content: EmptyView()).setup(in: appWorlds)
        let installed = appWorlds.getResource(ApplicationFramePacing.self)
        #expect(installed?.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120) == 120...120)
        #expect(installed?.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 60) == 60...60)
        #expect(installed?.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 240) == 120...120)
    }

    @Test
    func minimumFrameRateRoundTripsAndClampsInvalidValues() throws {
        let pacing = ApplicationFramePacing(maximumFramesPerSecond: 120, minimumFramesPerSecond: 120)
        let decoded = try JSONDecoder().decode(ApplicationFramePacing.self, from: JSONEncoder().encode(pacing))
        #expect(decoded.minimumFramesPerSecond == 120)
        #expect(decoded.resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120) == 120...120)
        #expect(ApplicationFramePacing(maximumFramesPerSecond: 60, minimumFramesPerSecond: 0)
            .resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120) == 1...60)
        #expect(ApplicationFramePacing(maximumFramesPerSecond: 60, minimumFramesPerSecond: 240)
            .resolvedFrameRateRange(forDisplayMaximumFramesPerSecond: 120) == 60...60)
    }
}
