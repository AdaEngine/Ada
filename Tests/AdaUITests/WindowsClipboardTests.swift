#if os(Windows)
@testable import AdaUI
import Testing

struct WindowsClipboardTests {
    @Test
    func pasteWhileAnotherThreadInspectsTheClipboard() {
        var copy = WindowsClipboardCopy(sequence: 15, text: "AdaUI clipboard round trip")
        #expect(copy.textForSequence(sequence: 15) == "AdaUI clipboard round trip")
        #expect(copy.textForSequence(sequence: 16) == nil)
        #expect(copy.textForSequence(sequence: 15) == nil)
    }

    @Test
    func unavailableSequenceCannotReusePreviousText() {
        var copy = WindowsClipboardCopy(sequence: 15, text: "AdaUI clipboard round trip")
        #expect(copy.textForSequence(sequence: 0) == nil)
        #expect(copy.textForSequence(sequence: 15) == nil)
    }
}
#endif
