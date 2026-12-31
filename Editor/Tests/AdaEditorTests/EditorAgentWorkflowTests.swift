import Testing

@testable import AdaEditor

@Suite
struct EditorAgentWorkflowTests {
    @Test func workflowEnvelopeDoesNotLeakIntoTheTranscript() {
        var stream = EditorAgentA2UIStream()
        let reply = "Review the plan.\n```ada-workflow\n{\"kind\":\"goal\"}\n```\nReady."
        for character in reply {
            _ = stream.append(String(character))
            #expect(!stream.displayText.contains("ada-workflow"))
        }
        _ = stream.finish()
        #expect(stream.displayText == "Review the plan.\nReady.")
    }
}
