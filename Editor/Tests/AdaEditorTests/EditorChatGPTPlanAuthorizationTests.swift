@testable import AdaEditor
import Foundation
import Testing

@Suite
struct EditorChatGPTPlanAuthorizationTests {
    private let origin = "https://cloud-test.adaengine.org"

    @Test
    func acceptsOnlyTheInitiatingCloudOriginAndAttempt() throws {
        let start = try #require(URL(string: origin + "/v1/ai/chatgpt-plan/authorize?launch=123"))
        let attempt = try EditorChatGPTPlanAuthorization(id: "attempt_1", authorizationURL: start, origin: origin)
        let callback = try #require(URL(string: origin + "/v1/ai/chatgpt-plan/mobile-return?attempt=attempt_1&code=one_time"))
        #expect(try attempt.returnCode(from: callback) == "one_time")
        #expect(attempt.attemptPath == "/ai/chatgpt-plan/attempts/attempt_1")

        for untrusted in [
            "https://cloud.adaengine.org/v1/ai/chatgpt-plan/mobile-return?attempt=attempt_1&code=one_time",
            origin + "/other?attempt=attempt_1&code=one_time",
            origin + "/v1/ai/chatgpt-plan/mobile-return?attempt=other&code=one_time",
            origin + "/v1/ai/chatgpt-plan/mobile-return?attempt=attempt_1&code=one_time&code=duplicate",
            origin + "/v1/ai/chatgpt-plan/mobile-return?attempt=attempt_1&code=one_time#untrusted",
            "adaeditor://cloud/callback?attempt=attempt_1&code=one_time"
        ] {
            let url = try #require(URL(string: untrusted))
            #expect(throws: EditorChatGPTPlanAuthorization.Failure.self) { try attempt.returnCode(from: url) }
        }
    }

    @Test
    func rejectsUnexpectedLaunchURLsAndIdentifiers() throws {
        for untrusted in [
            origin + "/v1/ai/chatgpt-plan/%61uthorize",
            origin + "/v1/ai/chatgpt-plan/authorize#untrusted",
            "https://user@cloud-test.adaengine.org/v1/ai/chatgpt-plan/authorize",
            "https://cloud-test.adaengine.org:444/v1/ai/chatgpt-plan/authorize",
            "https://example.com/v1/ai/chatgpt-plan/authorize"
        ] {
            let url = try #require(URL(string: untrusted))
            #expect(throws: EditorChatGPTPlanAuthorization.Failure.self) {
                try EditorChatGPTPlanAuthorization(id: "valid", authorizationURL: url, origin: origin)
            }
        }
        let start = try #require(URL(string: origin + "/v1/ai/chatgpt-plan/authorize"))
        #expect(throws: EditorChatGPTPlanAuthorization.Failure.self) {
            try EditorChatGPTPlanAuthorization(id: "../another", authorizationURL: start, origin: origin)
        }
    }
}
