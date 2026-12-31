@testable import AdaEditor
@_spi(AdaEngine) import AdaEngine
import Testing

@MainActor
@Suite
struct MobileFramePacingTests {
    @Test
    func interactiveRateTracksProMotionWithoutOverridingDeviceLimits() throws {
        let app = AppWorlds(main: World())
        MobileEditorFramePacingPlugin().setup(in: app)
        let pacing = try #require(app.getResource(ApplicationFramePacing.self))
        func range(
            _ display: Int = 120,
            idle: Bool = false,
            thermal: ApplicationFramePacing.ThermalState = .nominal
        ) -> ClosedRange<Int> {
            pacing.resolvedFrameRateRange(
                forDisplayMaximumFramesPerSecond: display,
                isIdle: idle,
                thermalState: thermal
            )
        }
        #expect(range() == 120...120)
        #expect(range(60) == 60...60)
        #expect(range(30) == 30...30)
        #expect(range(idle: true).upperBound <= 60)
        #expect(range(thermal: .fair).upperBound == 60)
        #expect(range(thermal: .serious).upperBound == 30)
        #expect(range(thermal: .critical).upperBound == 15)
        #expect(range() == 120...120)
    }
}
