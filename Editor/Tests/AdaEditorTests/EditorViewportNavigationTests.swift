@_spi(AdaEngine) import AdaEngine
import Testing

@testable import AdaEditor

@MainActor
@Suite("Scene View camera navigation")
struct EditorViewportNavigationTests {
    private func mouse(_ button: MouseButton, _ phase: MouseEvent.Phase, _ delta: Float = 0, shift: Bool = false) -> MouseEvent {
        MouseEvent(
            window: .empty,
            button: button,
            scrollDelta: Point(0, delta),
            mousePosition: Point(60, 80),
            phase: phase,
            modifierKeys: shift ? [.shift] : [],
            time: 0
        )
    }

    private func press(_ key: KeyCode) -> KeyEvent {
        KeyEvent(window: .empty, keyCode: key, modifiers: [], status: .down, time: 0, isRepeated: false)
    }

    @Test
    func switchingFromZoomToLookPreservesHeldShift() {
        let view = EditorSceneViewportModel()
        view.setDisplayMode(.threeD)
        _ = view.handleKeyEvent(press(.shift))
        _ = view.handleKeyEvent(press(.w))
        _ = view.handleMouseEvent(mouse(.scrollWheel, .changed, 1, shift: true))
        let start = view.threeDPosition
        _ = view.handleMouseEvent(mouse(.right, .began, shift: true))
        #expect(view.navigation.visible() == nil)
        _ = view.update(deltaTime: 1)
        #expect(abs((view.threeDPosition - start).length - 32) < 0.001)
    }

    @Test
    func shiftHeldBeforeFocusMatchesDisplayedSpeed() {
        let view = EditorSceneViewportModel()
        view.setDisplayMode(.threeD)
        let start = view.threeDPosition
        _ = view.handleMouseEvent(mouse(.right, .began, shift: true))
        _ = view.handleMouseEvent(mouse(.scrollWheel, .changed, 3, shift: true))
        _ = view.handleKeyEvent(KeyEvent(window: .empty, keyCode: .w, modifiers: [.shift], status: .down, time: 0, isRepeated: false))
        #expect(view.navigation.visible() == .speed(64))
        _ = view.update(deltaTime: 1)
        #expect(abs((view.threeDPosition - start).length - 64) < 0.001)
        let second = view.threeDPosition
        _ = view.handleKeyEvent(KeyEvent(window: .empty, keyCode: .shift, modifiers: [], status: .up, time: 1, isRepeated: false))
        _ = view.update(deltaTime: 1)
        #expect(abs((view.threeDPosition - second).length - 16) < 0.001)
        #expect(view.navigation.visible() == .speed(16))
    }

    @Test
    func adjustSpeedWithoutDolly() {
        let view = EditorSceneViewportModel()
        view.setDisplayMode(.threeD)
        let start = view.threeDPosition
        _ = view.handleMouseEvent(mouse(.right, .began))
        _ = view.handleMouseEvent(mouse(.scrollWheel, .changed, 3))
        #expect(view.threeDPosition == start)
        _ = view.handleKeyEvent(press(.w))
        _ = view.handleMouseEvent(mouse(.right, .ended))
        _ = view.update(deltaTime: 1)
        #expect(abs((view.threeDPosition - start).length - 16) < 0.001)
        _ = view.handleKeyEvent(press(.shift))
        _ = view.handleKeyEvent(press(.d))
        let second = view.threeDPosition
        _ = view.update(deltaTime: 1)
        #expect(abs((view.threeDPosition - second).length - 64) < 0.001)
    }

    @Test
    func fractionalWheelAndRelease() {
        let view = EditorSceneViewportModel()
        view.setDisplayMode(.threeD)
        let start = view.threeDPosition
        _ = view.handleMouseEvent(mouse(.right, .began))
        for _ in 0..<6 {
            _ = view.handleMouseEvent(mouse(.scrollWheel, .changed, -0.5))
        }
        _ = view.handleMouseEvent(mouse(.right, .ended))
        _ = view.handleMouseEvent(mouse(.scrollWheel, .changed, -1, shift: true))
        #expect((view.threeDPosition - (start - view.front3D * 4)).length < 0.001)
        _ = view.handleKeyEvent(press(.e))
        let before = view.threeDPosition
        _ = view.update(deltaTime: 1)
        #expect(abs(view.threeDPosition.y - before.y - 4) < 0.001)
    }

    @Test
    func zoomReversesExpiresAndSwitchesToSpeed() {
        var navigation = EditorViewportNavigation()
        let start = ContinuousClock.now
        let next = start.advanced(by: .milliseconds(500))
        #expect(navigation.scroll(3, adjustingSpeed: false, boosted: false, now: start) == 3)
        #expect(navigation.scroll(-1, adjustingSpeed: false, boosted: false, now: next) == -1)
        #expect(navigation.visible(at: next.advanced(by: .milliseconds(999))) == .travel(2))
        let expired = next.advanced(by: .seconds(1))
        #expect(navigation.visible(at: expired) == nil)
        _ = navigation.scroll(-1, adjustingSpeed: false, boosted: true, now: expired)
        #expect(navigation.visible(at: expired) == .travel(-4))
        _ = navigation.scroll(3, adjustingSpeed: true, boosted: true, now: expired)
        #expect(navigation.visible(at: expired) == .speed(64))
        _ = navigation.scroll(1, adjustingSpeed: false, boosted: false, now: expired)
        #expect(navigation.visible(at: expired) == .travel(1))
    }

    @Test
    func limitsUnitsAndInvalidMotion() {
        var navigation = EditorViewportNavigation()
        let now = ContinuousClock.now
        for invalid: Float in [0, .nan, .infinity, -.infinity] {
            #expect(navigation.scroll(invalid, adjustingSpeed: true, boosted: false, now: now) == 0)
        }
        #expect(navigation.visible(at: now) == nil)
        _ = navigation.scroll(500, adjustingSpeed: true, boosted: true, now: now)
        #expect(navigation.speed == 2048)
        #expect(navigation.visible(at: now)?.fill == 1)
        #expect(navigation.visible(at: now)?.label(language: .english) == "8192.0 m/s")
        _ = navigation.scroll(-500, adjustingSpeed: true, boosted: false, now: now)
        #expect(navigation.speed == 0.1)
        #expect(navigation.visible(at: now)?.fill == 0)
        #expect(navigation.visible(at: now)?.label(language: .russian) == "0,1 м/с")
        #expect(EditorViewportNavigation.Reading.travel(-0.02).label(language: .english) == "0.02 m")
        #expect(EditorViewportNavigation.Reading.travel(-1).symbol != EditorViewportNavigation.Reading.travel(1).symbol)
    }

    @Test
    func cancellationAndViewIsolation() {
        let view = EditorSceneViewportModel()
        view.setDisplayMode(.threeD)
        let start = view.threeDPosition
        _ = view.handleMouseEvent(mouse(.right, .began))
        _ = view.handleMouseEvent(mouse(.left, .ended))
        _ = view.handleMouseEvent(mouse(.scrollWheel, .changed, 3))
        _ = view.handleKeyEvent(press(.shift))
        #expect(view.navigation.visible() == .speed(64))
        _ = view.handleMouseEvent(mouse(.right, .cancelled))
        #expect(view.navigation.visible() == nil)
        _ = view.handleMouseEvent(mouse(.scrollWheel, .changed, 1))
        #expect(view.threeDPosition == start + view.front3D)
        #expect(view.navigation.speed == 16)
        #expect(EditorSceneViewportModel().navigation.speed == 8)
        view.setDisplayMode(.twoD)
        #expect(view.navigation.visible() == nil)
        view.setDisplayMode(.threeD)
        view.allowsFlightAdjustment = false
        _ = view.handleMouseEvent(mouse(.right, .began))
        _ = view.handleMouseEvent(mouse(.scrollWheel, .changed, 1))
        #expect(view.navigation.visible() == nil)
        #expect(view.navigation.speed == 16)
    }
}
