import AdaInput
@testable import AdaPlatform
@_spi(AdaEngine) @testable import AdaUI
import AdaUtils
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
}
