#if os(macOS) || os(Windows) || os(Linux)
import Foundation
import Testing

@testable import AdaEditor

@Suite("Desktop Window Play channel")
struct WindowPlayChannelTests {
    @Test func splitAndCoalescedMessagesSurviveLogs() throws {
        let session = UUID()
        var framer = WindowPlayFramer(session: session)
        let id = UUID()
        let body = Data("C:/тест проекта/набор\n😀".utf8)
        let request = WindowPlayMessage(kind: .reload, id: id, body: body)
        let second = try framer.encode(.init(kind: .ready))
        let wire = try Data("log without a newline".utf8) + framer.encode(request) + second
        for split in 0...wire.count {
            var replies: [WindowPlayMessage] = []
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
        var receiver = WindowPlayFramer(session: UUID())
        let old = try WindowPlayFramer(session: UUID()).encode(.init(kind: .stop))
        var count = 0
        try receiver.receive(old, handle: { _ in count += 1 }, log: { _ in })
        #expect(count == 0)
    }

    @Test func malformedMessageIsRejected() {
        var receiver = WindowPlayFramer(session: UUID())
        let broken = receiver.marker + Data("bad-json\n".utf8)
        #expect(throws: DecodingError.self) {
            try receiver.receive(broken, handle: { _ in }, log: { _ in })
        }
    }

    #if os(macOS)
        @Test func nativePlayerOwnsPipesAndReportsExit() async throws {
            let child = try DesktopPlayProcess(
                executable: URL(fileURLWithPath: "/bin/cat"), arguments: [], environment: [:]
            )
            defer { child.terminate() }
            #expect(child.processIdentifier != ProcessInfo.processInfo.processIdentifier)
            let wire = try WindowPlayFramer(session: UUID()).encode(.init(kind: .ready))
            try child.input.write(contentsOf: wire)
            try child.input.close()
            let reply = try child.output.readToEnd()
            #expect(reply == wire)
            var exits = child.exit.makeAsyncIterator()
            let status = await exits.next()
            #expect(status == 0)
            #expect(!child.isRunning)
        }

        @Test func childExitBeforeStopIsRecoverable() async throws {
            let child = try DesktopPlayProcess(
                executable: URL(fileURLWithPath: "/usr/bin/false"), arguments: [], environment: [:]
            )
            var exits = child.exit.makeAsyncIterator()
            let status = await exits.next()
            #expect(status == 1)
            #expect(throws: (any Error).self) { try child.input.write(contentsOf: Data([10])) }
        }

        @Test func missingExecutableFailsLaunch() {
            let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            #expect(throws: (any Error).self) {
                try DesktopPlayProcess(executable: missing, arguments: [], environment: [:])
            }
        }
    #endif
}
#endif
