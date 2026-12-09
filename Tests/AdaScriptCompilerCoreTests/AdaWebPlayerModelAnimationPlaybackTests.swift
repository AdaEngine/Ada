import AdaScriptCompilerCore
import Testing

@Suite("Web Player model animation playback scene component")
struct AdaWebPlayerModelAnimationPlaybackTests {
    @Test("Studio's default payload is accepted unchanged")
    func studioDefaults() throws {
        let playback = try AdaWebPlayerModelAnimationPlayback(clip: "", speed: 1, transitionDuration: 0.22)
        #expect(playback.clip.isEmpty)
        #expect(playback.speed == 1)
        #expect(playback.transitionDuration == 0.22)
    }

    @Test("Missing fields use the engine defaults")
    func defaults() throws {
        let playback = try AdaWebPlayerModelAnimationPlayback(clip: nil, speed: nil, transitionDuration: nil)
        #expect(playback.clip.isEmpty)
        #expect(playback.speed == 1)
        #expect(playback.transitionDuration == 0.22)
    }

    @Test("A negative speed is allowed so a clip can play backwards")
    func negativeSpeed() throws {
        #expect(try AdaWebPlayerModelAnimationPlayback(clip: "Walk", speed: -1, transitionDuration: 0).speed == -1)
    }

    @Test("Non-finite speed is rejected", arguments: [Double.infinity, -.infinity, .nan])
    func invalidSpeed(speed: Double) {
        #expect(throws: AdaWebPlayerProjectError.self) { try AdaWebPlayerModelAnimationPlayback(clip: nil, speed: speed, transitionDuration: nil) }
    }

    @Test("Invalid transition durations are rejected", arguments: [-0.1, .infinity, .nan, 3_600.5])
    func invalidTransition(duration: Double) {
        #expect(throws: AdaWebPlayerProjectError.self) { try AdaWebPlayerModelAnimationPlayback(clip: nil, speed: nil, transitionDuration: duration) }
    }
}
