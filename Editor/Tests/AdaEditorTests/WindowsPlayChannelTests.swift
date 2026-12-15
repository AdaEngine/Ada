#if os(Windows)
import Foundation
import Testing

@testable import AdaEditor

@Suite("Windows Window Play channel")
struct WindowsPlayChannelTests {
    @Test func splitAndCoalescedMessagesSurviveLogs() throws {
        let session = UUID()
        var framer = WindowsPlayFramer(session: session)
        let id = UUID()
        let body = Data("C:/тест проекта/набор\n😀".utf8)
        let request = WindowsPlayMessage(kind: .reload, id: id, body: body)
        let second = try framer.encode(.init(kind: .ready))
        let wire = try Data("log without a newline".utf8) + framer.encode(request) + second
        for split in 0...wire.count {
            var replies: [WindowsPlayMessage] = []
            var logs: [String] = []
            for part in [wire.prefix(split), wire.dropFirst(split)] {
                try framer.receive(part, handle: { replies.append($0) }, log: { logs.append($0) })
            }
            #expect(logs == ["log without a newline"])
            #expect(replies.map(\.kind) == [.reload, .ready])
            #expect(replies.first?.id == id)
            #expect(replies.first?.body == body)
        }
    }

    @Test func wrongSessionDoesNotDeliverACommand() throws {
        var receiver = WindowsPlayFramer(session: UUID())
        let old = try WindowsPlayFramer(session: UUID()).encode(.init(kind: .stop))
        var count = 0
        try receiver.receive(old, handle: { _ in count += 1 }, log: { _ in })
        #expect(count == 0)
    }

    @Test func malformedMessageIsRejected() {
        var receiver = WindowsPlayFramer(session: UUID())
        let broken = receiver.marker + Data("bad-json\n".utf8)
        #expect(throws: DecodingError.self) {
            try receiver.receive(broken, handle: { _ in }, log: { _ in })
        }
    }
}
#endif
