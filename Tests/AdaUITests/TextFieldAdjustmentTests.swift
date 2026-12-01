import AdaInput
@testable import AdaPlatform
@_spi(AdaEngine) @testable import AdaUI
import AdaUtils
import Foundation
import Math
import Testing

@MainActor
struct TextFieldAdjustmentTests {
    init() async throws {
        try Application.prepareForTest()
    }

    @Test
    func pressMustMoveHorizontallyBeforeAdjustingAndReleaseCommitsOnce() {
        var updates: [Float] = []
        var finishes: [Bool] = []
        var draft = "12"
        let tester = ViewTester {
            TextField("", text: Binding(get: { draft }, set: { draft = $0 }))
                .horizontalAdjustment(TextFieldHorizontalAdjustment(
                    beginEditing: { draft },
                    endEditing: { _, _ in true },
                    onAdjustment: { event in
                        switch event {
                        case .moved(let delta): updates.append(delta)
                        case .committed: finishes.append(true)
                        case .cancelled: finishes.append(false)
                        case .step: break
                        }
                    },
                    onStateChange: { _ in }
                ))
                .frame(width: 100, height: 32)
        }.setSize(Size(width: 200, height: 60)).performLayout()
        tester.sendMouseEvent(at: Point(100, 30), phase: .began)
        tester.sendMouseEvent(at: Point(103, 30), phase: .changed)
        #expect(updates.isEmpty)
        tester.sendMouseEvent(at: Point(111, 30), phase: .changed)
        tester.sendMouseEvent(at: Point(175, 30), phase: .changed)
        #expect(updates == [6, 64])
        #expect(finishes.isEmpty)
        tester.sendMouseEvent(at: Point(175, 30), phase: .ended)
        #expect(finishes == [true])

        tester.sendMouseEvent(at: Point(100, 30), phase: .began)
        tester.sendMouseEvent(at: Point(90, 30), phase: .changed)
        tester.sendKeyEvent(.escape)
        tester.sendMouseEvent(at: Point(90, 30), phase: .ended)
        #expect(updates.last == -5)
        #expect(finishes == [true, false])
    }

    @Test
    func clickOpensSelectedTextAndEnterSubmitsIt() {
        var draft = "12"
        var typed: [String] = []
        let tester = ViewTester {
            TextField("", text: Binding(get: { draft }, set: { draft = $0 }))
                .horizontalAdjustment(TextFieldHorizontalAdjustment(
                    beginEditing: { draft },
                    endEditing: { text, reason in
                        if reason == .submit { typed.append(text) }
                        return true
                    },
                    onAdjustment: { _ in },
                    onStateChange: { _ in }
                ))
                .frame(width: 100, height: 32)
        }.setSize(Size(width: 200, height: 60)).performLayout()
        let position = Point(100, 30)
        tester.sendMouseEvent(at: position, phase: .began)
        tester.sendTextInput("0")
        #expect(draft == "12")
        tester.sendMouseEvent(at: position, phase: .ended)
        tester.sendTextInput("-3.75")
        tester.sendKeyEvent(.enter)
        #expect(typed == ["-3.75"])
    }

    @Test
    func relativeMotionContinuesAtAFixedPositionAndReleaseCommitsOnce() {
        let drag = NumericDragFixture()
        drag.send(.began, x: 100)
        drag.send(.changed, x: 103)
        #expect(drag.manager.modes.isEmpty)
        drag.send(.changed, x: 111)
        drag.send(.changed, x: 115)
        drag.send(.changed, x: 180, delta: 12)
        drag.send(.changed, x: 180, delta: 0)
        drag.send(.changed, x: 195)
        drag.send(.changed, x: 180, delta: -4)
        drag.send(.ended, x: 5)

        #expect(drag.moves == [6, 4, 12, -4])
        #expect(drag.finishes == [true])
        #expect(drag.manager.modes == [.captured, .visible])
    }

    @Test
    func escapeAndWindowDeactivationCancelAndReleaseCapture() {
        let drag = NumericDragFixture()
        drag.send(.began, x: 100)
        drag.send(.changed, x: 110)
        drag.window.sendEvent(KeyEvent(window: drag.window.id, keyCode: .escape, modifiers: [], status: .down, time: 0, isRepeated: false))
        drag.send(.ended, x: 110)

        drag.send(.began, x: 100)
        drag.send(.changed, x: 110)
        drag.manager.resignActiveWindow(drag.window)
        drag.send(.changed, x: 180, delta: 14)
        drag.send(.ended, x: 180)

        #expect(drag.moves == [5, 5])
        #expect(drag.finishes == [false, false])
        #expect(drag.manager.modes == [.captured, .visible, .captured, .visible])
    }

    @Test
    func refusedOrOccupiedCaptureKeepsOrdinaryDragAvailable() {
        let drag = NumericDragFixture()
        drag.manager.acceptsCapture = false
        drag.send(.began, x: 100)
        drag.send(.changed, x: 110)
        drag.send(.changed, x: 125)
        drag.send(.ended, x: 130)
        #expect(drag.moves == [5, 15, 5])
        #expect(drag.finishes == [true])
        #expect(drag.manager.modes == [.captured])

        let otherOwner = UUID()
        drag.manager.acceptsCapture = true
        drag.manager.requestMouseMode(.captured, owner: otherOwner, window: drag.window.id)
        drag.send(.began, x: 100)
        drag.send(.changed, x: 110)
        drag.send(.ended, x: 110)
        #expect(drag.manager.modes == [.captured, .captured])
        #expect(drag.manager.mouseMode(owner: otherOwner) == .captured)
        drag.manager.releaseMouseMode(owner: otherOwner)
    }
}

@MainActor
private final class NumericDragFixture {
    let manager = NumericDragWindowManager()
    let window: UIWindow
    var moves: [Float] = []
    var finishes: [Bool] = []

    init() {
        let frame = Rect(x: 0, y: 0, width: 200, height: 60)
        window = UIWindow(frame: frame, configuration: .init(frame: frame), windowManager: manager)
        let tester = ViewTester {
            TextField("", text: .constant("12"))
                .horizontalAdjustment(TextFieldHorizontalAdjustment(
                    beginEditing: { "12" },
                    endEditing: { _, _ in true },
                    onAdjustment: { [weak self] event in
                        switch event {
                        case .moved(let delta): self?.moves.append(delta)
                        case .committed: self?.finishes.append(true)
                        case .cancelled: self?.finishes.append(false)
                        case .step: break
                        }
                    },
                    onStateChange: { _ in }
                ))
                .frame(width: 100, height: 32)
        }.setSize(frame.size).performLayout()
        window.addSubview(tester.containerView)
        manager.setActiveWindow(window)
    }

    func send(_ phase: MouseEvent.Phase, x: Float, delta: Float? = nil) {
        window.sendEvent(MouseEvent(
            window: window.id,
            button: .left,
            motionDelta: delta.map { Vector2(x: $0, y: 0) },
            mousePosition: Point(x, 30),
            phase: phase,
            modifierKeys: [],
            time: 0
        ))
    }
}

@MainActor
private final class NumericDragWindowManager: UIWindowManager {
    var acceptsCapture = true
    var modes: [Input.MouseMode] = []
    private var mode = Input.MouseMode.visible

    override func setCursorShape(_: Input.CursorShape) {}
    override func textInputFocusDidChange(_: Bool) {}
    override func getMouseMode() -> Input.MouseMode { mode }

    override func setMouseMode(_ mode: Input.MouseMode) {
        modes.append(mode)
        if mode != .captured || acceptsCapture {
            self.mode = mode
        }
    }
}
