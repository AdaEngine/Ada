import Testing

@testable import AdaEditor

@Suite("Native session presence rate")
struct EditorSessionPresenceTests {
    private let scene = "Assets/Scenes/Main.ascn"
    private func camera(_ x: Float) -> EditorSessionCamera {
        EditorSessionCamera(position: [x, 0, 0], rotation: [0, 0, 0, 1])
    }

    @Test("unchanged positions are suppressed and quick moves are coalesced")
    func rateAndChanges() {
        var publisher = EditorSessionPresencePublisher()
        #expect(publisher.sample(scene: scene, camera: camera(1), selected: nil, playing: false, at: 0)?.sequence == 1)
        #expect(publisher.sample(scene: scene, camera: camera(2), selected: nil, playing: false, at: 0.02) == nil)
        #expect(publisher.sample(scene: scene, camera: camera(3), selected: nil, playing: false, at: 0.08)?.sequence == 2)
        #expect(publisher.sample(scene: scene, camera: camera(3), selected: nil, playing: false, at: 0.3) == nil)
        #expect(publisher.sample(scene: scene, camera: camera(3), selected: "entity", playing: false, at: 0.4)?.selected == "entity")
    }

    @Test("entering Play freezes the last editor camera and leaving updates it")
    func freezesInPlay() {
        var publisher = EditorSessionPresencePublisher()
        _ = publisher.sample(scene: scene, camera: camera(1), selected: nil, playing: false, at: 0)
        let playing = publisher.sample(scene: scene, camera: camera(3), selected: nil, playing: true, at: 0.1)
        #expect(playing?.playing == true)
        #expect(playing?.camera == camera(1))
        #expect(publisher.sample(scene: scene, camera: camera(4), selected: nil, playing: true, at: 0.2) == nil)
        #expect(publisher.sample(scene: scene, camera: camera(5), selected: nil, playing: false, at: 0.3)?.camera == camera(5))
    }

    @MainActor
    @Test("remote motion interpolates between poses and treats opposite quaternion signs as one rotation")
    func smoothsRemoteMotion() {
        let start = camera(0)
        let target = EditorSessionCamera(position: [12, 0, 0], rotation: [0, 0, 0, -1])
        let intermediate = EditorSessionViewportCamera.smooth(from: start, to: target, deltaTime: 1 / 60)
        #expect(intermediate.position[0] > 0)
        #expect(intermediate.position[0] < target.position[0])
        #expect(intermediate.rotation == start.rotation)
        var current = intermediate
        for _ in 0..<90 {
            current = EditorSessionViewportCamera.smooth(from: current, to: target, deltaTime: 1 / 60)
        }
        #expect(current == target)
    }
}
