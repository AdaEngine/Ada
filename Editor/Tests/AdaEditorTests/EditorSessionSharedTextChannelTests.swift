import Foundation
import Testing

@testable import AdaEditor

@Suite("Native shared text channel")
struct EditorSessionSharedTextChannelTests {
    @Test("native session accepts browser text wire shapes")
    func browserTextWire() throws {
        let path = "Sources/Main.ada"
        let request = UUID().uuidString.lowercased()
        let document = UUID().uuidString.lowercased()
        let open = try JSONSerialization.data(withJSONObject: [
            "v": 1, "type": "edit.text.open", "path": path, "request": request
        ])
        let state = try JSONSerialization.data(withJSONObject: [
            "v": 1, "type": "edit.text.state", "path": path, "request": request,
            "document": document, "revision": 0, "count": 1
        ])
        let chunk = try JSONSerialization.data(withJSONObject: [
            "v": 1, "type": "edit.text.chunk", "path": path, "request": request,
            "index": 0, "data": #"{"baseline":"a😀b","entries":[]}"#
        ])

        #expect(EditorSessionHostWire.decodeGuest(open) != nil)
        #expect(EditorSessionMessage.decode(state) != nil)
        #expect(EditorSessionMessage.decode(chunk) != nil)
    }

    @Test("two admitted editors converge through the host and undo only their own text")
    func concurrentGuestText() throws {
        let path = "Sources/Main.ada"
        let owner = UUID()
        let anna = UUID()
        let mia = UUID()
        let initial = "start\r\nfinish"
        var persisted = initial
        var commits: [UUID] = []
        var host = try makeHost(owner: owner, path: path, text: initial)
        let commit: (EditorSessionTextCommit) -> Bool = { update in
            guard update.path == path, update.before.utf8.elementsEqual(persisted.utf8) else {
                return false
            }
            commits.append(update.author)
            persisted = update.text
            return true
        }
        var first = try join(anna, owner: owner, host: &host)
        var second = try join(mia, owner: owner, host: &host)
        first.openText(path: path)
        second.openText(path: path)
        send(&first, to: &host, at: 2, read: { _ in persisted }, commit: commit)
        send(&second, to: &host, at: 2, read: { _ in persisted }, commit: commit)
        let start = try drain(&host, at: 2).reversed()
        deliver(Array(start), to: &first, owner: owner)
        deliver(Array(start), to: &second, owner: owner)

        #expect(first.textDocument(path: path)?.ready == true)
        #expect(second.textDocument(path: path)?.text == "start\nfinish")
        let firstApplied = first.editText(path: path, changes: [.init(from: 0, to: 0, insert: "😀")])
        let secondApplied = second.editText(path: path, changes: [.init(from: 12, to: 12, insert: "!")])
        #expect(firstApplied && secondApplied)
        #expect(first.textDocument(path: path)?.text == "😀start\nfinish")
        #expect(second.textDocument(path: path)?.text == "start\nfinish!")

        send(&first, to: &host, at: 3, read: { _ in persisted }, commit: commit)
        send(&second, to: &host, at: 3, read: { _ in persisted }, commit: commit)
        let accepted = Array(try drain(&host, at: 3).reversed())
        deliver(accepted, to: &first, owner: owner)
        deliver(accepted, to: &second, owner: owner)
        #expect(first.textDocument(path: path)?.text == "😀start\nfinish!")
        #expect(second.textDocument(path: path)?.text == "😀start\nfinish!")
        #expect(commits == [anna, mia])
        #expect(persisted == "😀start\r\nfinish!")

        let undone = first.undoText(path: path, undo: true)
        #expect(undone)
        send(&first, to: &host, at: 4, read: { _ in persisted }, commit: commit)
        let reverted = try drain(&host, at: 4)
        deliver(reverted, to: &first, owner: owner)
        deliver(reverted, to: &second, owner: owner)
        #expect(first.textDocument(path: path)?.text == "start\nfinish!")
        #expect(second.textDocument(path: path)?.text == "start\nfinish!")
        #expect(commits == [anna, mia, anna])
        #expect(persisted == "start\r\nfinish!")
    }

    @Test("text edits retain existing raw line endings and choose a file's ending for inserted lines", arguments: [false, true])
    func workspaceKeepsExistingLineEndings(mixed: Bool) throws {
        let path = "Sources/Main.ada"
        let owner = UUID()
        let ending = mixed ? "\r\n" : "\r"
        let middle = mixed ? "\n" : "\r"
        let initial = "start" + ending + "😀" + middle + "finish"
        var persisted = initial
        var recordedBefore: [String] = []
        let commit: (EditorSessionTextCommit) -> Bool = { update in
            guard update.before.utf8.elementsEqual(persisted.utf8) else {
                return false
            }
            recordedBefore.append(update.before)
            persisted = update.text
            return true
        }
        var host = try makeHost(owner: owner, path: path, text: initial)
        var guest = try join(UUID(), owner: owner, host: &host)
        guest.openText(path: path)
        send(&guest, to: &host, at: 2, read: { _ in persisted }, commit: commit)
        deliver(try drain(&host, at: 2), to: &guest, owner: owner)
        #expect(guest.textDocument(path: path)?.text == "start\n😀\nfinish")

        let inserted = guest.editText(path: path, changes: [.init(from: 15, to: 15, insert: "\nnext")])
        #expect(inserted)
        send(&guest, to: &host, at: 3, read: { _ in persisted }, commit: commit)
        deliver(try drain(&host, at: 3), to: &guest, owner: owner)
        let appended = initial + ending + "next"
        #expect(persisted.utf8.elementsEqual(appended.utf8))
        #expect(guest.textDocument(path: path)?.text == "start\n😀\nfinish\nnext")

        let replaced = guest.editText(path: path, changes: [
            .init(from: 6, to: 8, insert: "😎\nX"),
            .init(from: 15, to: 15, insert: "!")
        ])
        #expect(replaced)
        send(&guest, to: &host, at: 4, read: { _ in persisted }, commit: commit)
        deliver(try drain(&host, at: 4), to: &guest, owner: owner)
        let expected = "start" + ending + "😎" + ending + "X" + middle + "finish!" + ending + "next"
        #expect(persisted.utf8.elementsEqual(expected.utf8))
        #expect(guest.textDocument(path: path)?.text == "start\n😎\nX\nfinish!\nnext")
        #expect(recordedBefore.map { Array($0.utf8) } == [Array(initial.utf8), Array(appended.utf8)])
    }

    @Test("joining a lone CR and a distinct LF keeps both logical lines")
    func mixedLineEndingsStayDistinctOnDeletion() throws {
        let path = "Sources/Main.ada"
        let owner = UUID()
        let initial = "a\rb\nc"
        var persisted = initial
        var host = try makeHost(owner: owner, path: path, text: initial)
        let changed = host.editLocalText(path: path, before: initial, changes: [.init(from: 2, to: 3, insert: "")], at: 1) { update in
            persisted = update.text
            return true
        }

        #expect(changed)
        #expect(persisted.utf8.elementsEqual("a\r\r\nc".utf8))
    }

    @Test("state chunks keep a Unicode scalar intact at the wire boundary")
    func snapshotScalarBoundary() throws {
        let path = "Sources/Main.ada"
        let owner = UUID()
        let text = String(repeating: "a", count: EditorSessionTextWire.chunkUnits - #"{"baseline":""#.utf16.count - 1) + "😀b"
        var host = try makeHost(owner: owner, path: path, text: "")
        var guest = try join(UUID(), owner: owner, host: &host)
        guest.openText(path: path)
        send(&guest, to: &host, at: 2, read: { _ in text }, commit: { _ in false })
        let frames = try drain(&host, at: 2)
        let wire = frames.compactMap { EditorSessionTextWire.decode($0.frame, fromGuest: false) }
        #expect(wire.filter { $0.type == .chunk }.count == 2)
        deliver(Array(frames.reversed()), to: &guest, owner: owner)
        #expect(guest.textDocument(path: path)?.text == text)
    }

    @Test("host local commands update the same replica and obey lease ownership")
    func hostLocalText() throws {
        let owner = UUID()
        let path = "Sources/Main.ada"
        var host = try makeHost(owner: owner, path: path, text: "start")
        var guest = try join(UUID(), owner: owner, host: &host)
        var persisted = "start"
        let commit: (EditorSessionTextCommit) -> Bool = { update in
            guard update.before == persisted && update.author == owner else {
                return false
            }
            persisted = update.text
            return true
        }
        guest.openText(path: path)
        send(&guest, to: &host, at: 2, read: { _ in persisted }, commit: commit)
        deliver(try drain(&host, at: 2), to: &guest, owner: owner)
        let edits = [EditorSessionSharedText.Change(from: 5, to: 5, insert: "!")]
        let edited = host.editLocalText(path: path, before: "start", changes: edits, at: 3, commitText: commit)
        #expect(edited)
        let request = UUID()
        host.submitWriteLease(.acquire(request, paths: [path]), at: 4)
        let generation = try #require(host.writeLeaseResult(for: request)?.generation)
        let blocked = host.replaceLocalText(path: path, before: "start!", text: "end", at: 5, commitText: commit)
        #expect(!blocked)
        let accepted = host.replaceLeasedLocalText(
            path: path, before: "start!", text: "end", request: request, generation: generation, at: 5, commitText: commit
        )
        #expect(accepted)
        host.submitWriteLease(.release(request, generation: generation), at: 6)
        let undone = host.undoLocalText(path: path, undo: true, at: 6, commitText: commit)
        #expect(undone)
        deliver(try drain(&host, at: 6), to: &guest, owner: owner)
        #expect(guest.textDocument(path: path)?.text == "start!")
        #expect(persisted == "start!")
    }

    @Test("a lock handoff checks accepted text before replay or reviewed resolution", arguments: [false, true])
    func deferredEditHandoff(retryResolution: Bool) throws {
        let path = "Sources/Main.ada"
        let owner = UUID()
        var host = try makeHost(owner: owner, path: path, text: "abc")
        var guest = try join(UUID(), owner: owner, host: &host)
        var persisted = "abc"
        let commit: (EditorSessionTextCommit) -> Bool = { update in
            guard update.before == persisted else {
                return false
            }
            persisted = update.text
            return true
        }
        guest.openText(path: path)
        send(&guest, to: &host, at: 2, read: { _ in persisted }, commit: commit)
        deliver(try drain(&host, at: 2), to: &guest, owner: owner)

        let changed = guest.editText(path: path, changes: [.init(from: 1, to: 2, insert: "X")])
        #expect(changed)
        let request = UUID()
        host.submitWriteLease(.acquire(request, paths: [path]), at: 3)
        let generation = try #require(host.writeLeaseResult(for: request)?.generation)
        deliver(try drain(&host, at: 3), to: &guest, owner: owner)
        let replaced = host.replaceLeasedLocalText(
            path: path, before: "abc", text: "aYc", request: request, generation: generation, at: 4, commitText: commit
        )
        #expect(replaced)
        send(&guest, to: &host, at: 4, read: { _ in persisted }, commit: commit)
        host.submitWriteLease(.release(request, generation: generation), at: 4)
        let queued = try drain(&host, at: 4)
        let heldText = queued.filter { EditorSessionTextWire.decode($0.frame, fromGuest: false)?.type == .accepted }
        let unlock = queued.filter { EditorSessionTextWire.decode($0.frame, fromGuest: false)?.type != .accepted }
        deliver(Array(unlock.reversed()), to: &guest, owner: owner)

        #expect(guest.textDocument(path: path)?.ready == false)
        #expect(guest.textDocument(path: path)?.conflict?.proposed == "aXc")
        send(&guest, to: &host, at: 5, read: { _ in persisted }, commit: commit)
        deliver(try drain(&host, at: 5), to: &guest, owner: owner)
        deliver(heldText, to: &guest, owner: owner)
        #expect(guest.textDocument(path: path)?.acceptedText == "aYc")
        #expect(guest.textDocument(path: path)?.conflict?.reason == "changed")
        #expect(guest.textDocument(path: path)?.conflict?.proposed == "aXc")
        #expect(persisted == "aYc")
        guard retryResolution else {
            let unsent = "a local resolution draft"
            guest.rememberTextResolution(path: path, text: unsent)
            #expect(guest.textDocument(path: path)?.conflict?.proposed == unsent)
            guest.disconnected(peer: owner)
            #expect(guest.pendingText[path] == unsent)
            return
        }

        let reviewedRevision = try #require(guest.textDocument(path: path)?.revision)
        let updated = host.replaceLocalText(path: path, before: "aYc", text: "aZc", at: 6, commitText: commit)
        #expect(updated)
        let delayedUpdate = try drain(&host, at: 6)
        let preview = "aReviewedc"
        let submitted = guest.resolveTextConflict(path: path, revision: reviewedRevision, resolution: preview)
        #expect(submitted)
        let submit = guest.outgoing.compactMap { EditorSessionTextWire.decode($0, fromGuest: true) }.first
        #expect(submit?.base == reviewedRevision)
        send(&guest, to: &host, at: 7, read: { _ in persisted }, commit: commit)
        #expect(persisted == "aZc")
        deliver(delayedUpdate, to: &guest, owner: owner)
        deliver(try drain(&host, at: 7), to: &guest, owner: owner)
        #expect(guest.textDocument(path: path)?.ready == false)
        #expect(guest.textDocument(path: path)?.conflict?.proposed == preview)

        send(&guest, to: &host, at: 8, read: { _ in persisted }, commit: commit)
        deliver(try drain(&host, at: 8), to: &guest, owner: owner)
        #expect(guest.textDocument(path: path)?.ready == true)
        #expect(guest.textDocument(path: path)?.acceptedText == "aZc")
        #expect(guest.textDocument(path: path)?.conflict?.proposed == preview)

        let refreshedRevision = try #require(guest.textDocument(path: path)?.revision)
        let retried = guest.resolveTextConflict(path: path, revision: refreshedRevision, resolution: preview)
        #expect(retried)
        send(&guest, to: &host, at: 9, read: { _ in persisted }, commit: commit)
        deliver(try drain(&host, at: 9), to: &guest, owner: owner)
        #expect(persisted == preview)
        #expect(guest.textDocument(path: path)?.conflict == nil)
    }

    @Test("a forged clock jump cannot advance or poison the authoritative document")
    func boundsAcceptedClock() throws {
        let path = "Sources/Main.ada"
        let owner = UUID()
        var host = try makeHost(owner: owner, path: path, text: "abc")
        var guest = try join(UUID(), owner: owner, host: &host)
        var persisted = "abc"
        let commit: (EditorSessionTextCommit) -> Bool = { update in
            guard update.before == persisted else {
                return false
            }
            persisted = update.text
            return true
        }
        guest.openText(path: path)
        send(&guest, to: &host, at: 2, read: { _ in persisted }, commit: commit)
        let initial = try drain(&host, at: 2)
        let state = initial.compactMap { EditorSessionTextWire.decode($0.frame, fromGuest: false) }.first { $0.type == .state }
        let document = try #require(state?.document)
        deliver(initial, to: &guest, owner: owner)

        let operation = EditorSessionSharedText.Operation(
            id: UUID().uuidString.lowercased(), clock: 10_000, kind: .change, inserts: [.init(after: nil, text: "forged")], removes: []
        )
        let msg = EditorSessionTextWire(type: .submit, path: path, document: document, operation: .value(operation))
        let data = try #require(EditorSessionTextWire.encode(msg))
        host.receive(data, from: guest.peerID, at: 3, readText: { _ in persisted }, commitText: commit)
        let denied = try drain(&host, at: 3)
        #expect(denied.compactMap { EditorSessionTextWire.decode($0.frame, fromGuest: false) }.first?.type == .rejected)
        #expect(persisted == "abc")

        let edited = guest.editText(path: path, changes: [.init(from: 3, to: 3, insert: "!")])
        #expect(edited)
        send(&guest, to: &host, at: 4, read: { _ in persisted }, commit: commit)
        deliver(try drain(&host, at: 4), to: &guest, owner: owner)
        #expect(guest.textDocument(path: path)?.revision == 1)
        #expect(persisted == "abc!")
    }

    @Test("text readers expose only exact members of the portable project inventory")
    func unavailableTextIsNeverRead() throws {
        let owner = UUID()
        let shared = "Sources/Main.ada"
        var host = try makeHost(owner: owner, path: shared, text: "shared")
        var guest = try join(UUID(), owner: owner, host: &host)
        var accessed: [String] = []
        let read: (String) -> String? = { path in
            accessed.append(path)
            return "workspace"
        }
        let unshared = ["Sources/main.ada", "Sources/LocalOnly.ada"]
        var forged: [String: String] = [:]
        for path in unshared {
            guest.openText(path: path)
            #expect(guest.textDocument(path: path) == nil)
            let request = UUID().uuidString.lowercased()
            let open = EditorSessionTextWire(type: .open, path: path, request: request)
            let frame = try #require(EditorSessionTextWire.encode(open))
            forged[path] = request
            host.receive(frame, from: guest.peerID, at: 2, readText: read)
        }
        guest.openText(path: shared)
        send(&guest, to: &host, at: 2, read: read)
        let responses = try drain(&host, at: 2)
        deliver(responses, to: &guest, owner: owner)

        #expect(accessed == [shared])
        #expect(guest.textDocument(path: shared)?.text == "workspace")
        for (path, request) in forged {
            let messages = responses.compactMap { EditorSessionTextWire.decode($0.frame, fromGuest: false) }
                .filter { $0.request == request }
            #expect(messages.map(\.type) == [.unavailable])
            #expect(messages.first?.path == path)
        }

        let changed = host.replaceLocalText(path: "Sources/LocalOnly.ada", before: "private", text: "updated", at: 3) { _ in
            Issue.record("A non-shared file must not reach the shared commit callback")
            return true
        }
        #expect(!changed)
    }

    private func makeHost(owner: UUID, path: String, text: String) throws -> EditorSessionHost {
        try EditorSessionHost(
            peer: owner,
            name: "Host",
            expiresAt: 7_200,
            project: EditorSessionProject(title: "Project", files: [path: Data(text.utf8)]),
            editing: true
        )
    }

    private func join(_ peer: UUID, owner: UUID, host: inout EditorSessionHost) throws -> EditorSessionGuest {
        var guest = EditorSessionGuest(peerID: peer, name: "Guest", editing: true)
        guest.connected(host: owner)
        send(&guest, to: &host, at: 0)
        host.admit(peer, at: 1)
        deliver(try drain(&host, at: 1), to: &guest, owner: owner)
        return guest
    }

    private func send(
        _ guest: inout EditorSessionGuest,
        to host: inout EditorSessionHost,
        at now: TimeInterval,
        read: ((String) -> String?)? = nil,
        commit: ((EditorSessionTextCommit) -> Bool)? = nil
    ) {
        let messages = guest.outgoing
        guest.outgoing = []
        for message in messages {
            host.receive(message, from: guest.peerID, at: now, readText: read, commitText: commit)
        }
    }

    private func drain(_ host: inout EditorSessionHost, at now: TimeInterval) throws -> [EditorSessionPacer.Outgoing] {
        var frames: [EditorSessionPacer.Outgoing] = []
        while let outgoing = try host.next(at: now) { frames.append(outgoing) }
        return frames
    }

    private func deliver(_ frames: [EditorSessionPacer.Outgoing], to guest: inout EditorSessionGuest, owner: UUID) {
        for frame in frames where frame.recipient == guest.peerID {
            guest.receive(from: owner, payload: frame.frame)
        }
    }
}
