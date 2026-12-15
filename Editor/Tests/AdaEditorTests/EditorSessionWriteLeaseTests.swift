import Foundation
import Testing

@testable import AdaEditor

@Suite("Native session write leases")
struct EditorSessionWriteLeaseTests {
    private let owner = UUID()
    private let first = UUID()
    private let second = UUID()
    private let viewer = UUID()

    private func host(editing: Bool = true) throws -> EditorSessionHost {
        try EditorSessionHost(
            peer: owner,
            name: "Host",
            expiresAt: 7_200,
            project: EditorSessionProject(title: "Project", files: ["Sources/Main.ada": Data("initial".utf8)]),
            editing: editing
        )
    }

    private func hello(_ peer: UUID, editing: Bool, host: inout EditorSessionHost) -> EditorSessionGuest {
        var guest = EditorSessionGuest(peerID: peer, name: "Guest", editing: editing)
        guest.connected(host: owner)
        send(&guest, to: &host, at: 0)
        return guest
    }

    private func send(_ guest: inout EditorSessionGuest, to host: inout EditorSessionHost, at now: TimeInterval) {
        let messages = guest.outgoing
        guest.outgoing.removeAll()
        for message in messages {
            host.receive(message, from: guest.peerID, at: now)
        }
    }

    private func submit(_ request: EditorSessionWriteLeaseRequest, from guest: inout EditorSessionGuest) {
        let submitted = guest.submitWriteLease(request)
        #expect(submitted)
    }

    private func drain(_ host: inout EditorSessionHost, at now: TimeInterval) throws -> [EditorSessionPacer.Outgoing] {
        var messages: [EditorSessionPacer.Outgoing] = []
        while let message = try host.next(at: now) {
            messages.append(message)
        }
        return messages
    }

    private func deliver(_ messages: [EditorSessionPacer.Outgoing], to guest: inout EditorSessionGuest) {
        for message in messages where message.recipient == guest.peerID {
            guest.receive(from: owner, payload: message.frame)
        }
    }

    @Test("only opted-in guests receive write leases after admission and initial sync")
    func editingNegotiation() throws {
        var host = try host()
        var guest = hello(first, editing: true, host: &host)
        var legacy = hello(viewer, editing: false, host: &host)
        let request = UUID()
        let early = EditorSessionMessage.writeLeaseRequest(.acquire(request, paths: ["Sources/Main.ada"]))
        host.receive(early, from: first, at: 1)
        #expect(try drain(&host, at: 1).isEmpty)
        #expect(!guest.canRequestWriteLease)

        host.admit(first, at: 2)
        host.admit(viewer, at: 2)
        host.receive(early, from: first, at: 2)
        let initial = try drain(&host, at: 2)
        deliver(Array(initial.reversed()), to: &guest)
        deliver(initial, to: &legacy)

        #expect(guest.state == .live)
        #expect(guest.canRequestWriteLease)
        #expect(guest.editLocks?.revision == 0)
        #expect(legacy.state == .live)
        #expect(!legacy.canRequestWriteLease)
        #expect(legacy.editLocks == nil)

        host.receive(early, from: viewer, at: 3)
        #expect(try drain(&host, at: 3).isEmpty)
        submit(.acquire(request, paths: ["Sources/Main.ada"]), from: &guest)
        send(&guest, to: &host, at: 4)
        let granted = try drain(&host, at: 4)
        #expect(granted.allSatisfy { $0.recipient == first })
        deliver(granted, to: &guest)
        #expect(guest.writeLeaseResults[request]?.state == .granted)
        #expect(guest.editLocks?.leases == [EditorSessionEditLock(peer: first, paths: ["Sources/Main.ada"])])
    }

    @Test("an editing-capable guest can still view an older host")
    func fallsBackToViewer() throws {
        var host = try host(editing: false)
        var guest = hello(first, editing: true, host: &host)
        host.admit(first, at: 1)
        deliver(try drain(&host, at: 1), to: &guest)

        #expect(guest.state == .live)
        #expect(!guest.canRequestWriteLease)
        let submitted = guest.submitWriteLease(.acquire(UUID(), paths: ["Sources/Main.ada"]))
        #expect(!submitted)
    }

    @Test("overlapping sets queue without reserving part of a set")
    func atomicQueueAndTamperProtection() throws {
        var host = try host()
        var anna = hello(first, editing: true, host: &host)
        var mia = hello(second, editing: true, host: &host)
        host.admit(first, at: 1)
        host.admit(second, at: 1)
        let initial = try drain(&host, at: 1)
        deliver(initial, to: &anna)
        deliver(initial, to: &mia)

        let holding = UUID()
        let combined = UUID()
        let later = UUID()
        let disjoint = UUID()
        submit(.acquire(holding, paths: ["Sources/Main.ada"]), from: &anna)
        send(&anna, to: &host, at: 2)
        submit(.acquire(combined, paths: ["Sources/main.ada", "Docs/Design.md"]), from: &mia)
        submit(.acquire(later, paths: ["Docs/design.md"]), from: &mia)
        submit(.acquire(disjoint, paths: ["Tests/Smoke.ada"]), from: &mia)
        send(&mia, to: &host, at: 3)

        let competing = try drain(&host, at: 3)
        deliver(competing, to: &anna)
        deliver(competing, to: &mia)
        #expect(mia.writeLeaseResults[combined]?.state == .queued)
        #expect(mia.writeLeaseResults[later]?.state == .queued)
        #expect(mia.writeLeaseResults[disjoint]?.state == .granted)
        #expect(mia.editLocks?.leases.flatMap(\.paths) == ["Sources/Main.ada", "Tests/Smoke.ada"])

        let generation = try #require(anna.writeLeaseResults[holding]?.generation)
        host.receive(EditorSessionMessage.writeLeaseRequest(.release(holding, generation: generation)), from: second, at: 4)
        host.receive(EditorSessionMessage.writeLeaseRequest(.release(holding, generation: generation + 1)), from: first, at: 4)
        #expect(try drain(&host, at: 4).isEmpty)

        host.receive(EditorSessionMessage.writeLeaseRequest(.release(holding, generation: generation)), from: first, at: 5)
        let released = try drain(&host, at: 5)
        deliver(released, to: &anna)
        deliver(released, to: &mia)
        #expect(anna.writeLeaseResults[holding]?.state == .released)
        #expect(mia.writeLeaseResults[combined]?.state == .granted)
        #expect(mia.writeLeaseResults[later]?.state == .queued)
        #expect(mia.editLocks?.leases.flatMap(\.paths) == ["Tests/Smoke.ada", "Sources/main.ada", "Docs/Design.md"])

        host.receive(EditorSessionMessage.writeLeaseRequest(.acquire(holding, paths: ["Docs/Other.md"])), from: first, at: 6)
        let replayed = try drain(&host, at: 6)
        #expect(replayed.count == 1)
        deliver(replayed, to: &anna)
        #expect(anna.writeLeaseResults[holding]?.state == .released)
    }

    @Test("a cancellation arriving after the grant still releases the same request")
    func crossedCancellation() throws {
        var host = try host()
        var guest = hello(first, editing: true, host: &host)
        host.admit(first, at: 1)
        deliver(try drain(&host, at: 1), to: &guest)
        let request = UUID()
        submit(.acquire(request, paths: ["Sources/Main.ada"]), from: &guest)
        submit(.release(request, generation: nil), from: &guest)
        send(&guest, to: &host, at: 2)
        deliver(Array(try drain(&host, at: 2).reversed()), to: &guest)

        #expect(guest.writeLeaseResults[request]?.state == .released)
        #expect(guest.writeLeaseResults[request]?.reason == .canceled)
        #expect(guest.editLocks?.leases.isEmpty == true)
    }

    @Test("invalid path sets do not reserve any part of the project")
    func invalidPathsDoNotReserve() throws {
        var host = try host()
        let invalid = [
            ["Sources/Main.ada", "Sources/main.ada"],
            ["Docs/Parent.txt", "Docs/Parent.txt/Child.md"],
            ["Docs/attachments/Notes.md"],
            ["Sources/CON/Notes.ada"],
            ["Assets/Image.png"],
            [".ada/project.json"]
        ]
        for paths in invalid {
            let request = UUID()
            host.submitWriteLease(.acquire(request, paths: paths), at: 1)
            #expect(host.writeLeaseResult(for: request)?.state == .rejected)
            #expect(host.writeLeaseResult(for: request)?.reason == .invalid)
            host.submitWriteLease(.acquire(request, paths: ["Sources/Main.ada"]), at: 1)
            #expect(host.writeLeaseResult(for: request)?.state == .rejected)
        }
        let valid = UUID()
        host.submitWriteLease(.acquire(valid, paths: ["Sources/Main.ada", "Docs/Notes.txt", "Assets/Scenes/Main.ascn"]), at: 2)
        #expect(host.writeLeaseResult(for: valid)?.state == .granted)
    }

    @Test("renewing cannot move a lease beyond its hard deadline")
    func hardDeadline() throws {
        var host = try host()
        let request = UUID()
        let paths = ["Sources/Main.ada"]
        host.submitWriteLease(.acquire(request, paths: paths), at: 1)
        let generation = try #require(host.writeLeaseResult(for: request)?.generation)
        for seconds in stride(from: 16, through: 120, by: 15) {
            let now = TimeInterval(seconds)
            host.submitWriteLease(.renew(request, generation: generation), at: now)
            #expect(host.authorizesWriteLease(paths, from: owner, request: request, generation: generation, at: now))
        }

        #expect(!host.authorizesWriteLease(paths, from: owner, request: request, generation: generation, at: 121))
        _ = try drain(&host, at: 121)
        #expect(host.writeLeaseResult(for: request)?.state == .released)
        #expect(host.writeLeaseResult(for: request)?.reason == .expired)
    }

    @Test("a cancellation arriving before the acquire prevents a grant")
    func reorderedCancellation() throws {
        var host = try host()
        var guest = hello(first, editing: true, host: &host)
        host.admit(first, at: 1)
        deliver(try drain(&host, at: 1), to: &guest)

        let request = UUID()
        submit(.acquire(request, paths: ["Sources/Main.ada"]), from: &guest)
        submit(.release(request, generation: nil), from: &guest)
        guest.outgoing.reverse()
        send(&guest, to: &host, at: 2)
        deliver(try drain(&host, at: 2), to: &guest)

        #expect(guest.writeLeaseResults[request]?.state == .released)
        #expect(guest.writeLeaseResults[request]?.reason == .canceled)
        #expect(guest.editLocks?.revision == 0)
    }

    @Test("the guest can request a lease as soon as the initial document arrives")
    func readinessDoesNotWaitForEndMarker() throws {
        var host = try host()
        var guest = hello(first, editing: true, host: &host)
        host.admit(first, at: 1)
        while !guest.canRequestWriteLease {
            let outgoing = try host.next(at: 1)
            let frame = try #require(outgoing)
            deliver([frame], to: &guest)
        }
        #expect(host.hasOutgoing)

        let request = UUID()
        submit(.acquire(request, paths: ["Sources/Main.ada"]), from: &guest)
        send(&guest, to: &host, at: 1)
        deliver(try drain(&host, at: 1), to: &guest)

        #expect(guest.writeLeaseResults[request]?.state == .granted)
    }

    @Test("expiry and disconnect hand the file to the next owner")
    func expiryAndDisconnect() throws {
        var host = try host()
        var anna = hello(first, editing: true, host: &host)
        var mia = hello(second, editing: true, host: &host)
        host.admit(first, at: 1)
        host.admit(second, at: 1)
        let initial = try drain(&host, at: 1)
        deliver(initial, to: &anna)
        deliver(initial, to: &mia)

        let expiring = UUID()
        let next = UUID()
        submit(.acquire(expiring, paths: ["Sources/Main.ada"]), from: &anna)
        submit(.acquire(next, paths: ["Sources/Main.ada"]), from: &mia)
        send(&anna, to: &host, at: 2)
        send(&mia, to: &host, at: 3)
        let beforeExpiry = try drain(&host, at: 3)
        deliver(beforeExpiry, to: &anna)
        deliver(beforeExpiry, to: &mia)
        let oldGeneration = try #require(anna.writeLeaseResults[expiring]?.generation)

        let expired = try drain(&host, at: 22)
        deliver(expired, to: &anna)
        deliver(expired, to: &mia)
        #expect(anna.writeLeaseResults[expiring]?.reason == .expired)
        #expect(mia.writeLeaseResults[next]?.state == .granted)
        let newGeneration = try #require(mia.writeLeaseResults[next]?.generation)
        #expect(newGeneration > oldGeneration)
        #expect(!host.authorizesWriteLease(["Sources/Main.ada"], from: first, request: expiring, generation: oldGeneration, at: 22))
        #expect(host.authorizesWriteLease(["Sources/Main.ada"], from: second, request: next, generation: newGeneration, at: 22))
        #expect(!host.authorizesWriteLease(["Sources/Other.ada"], from: second, request: next, generation: newGeneration, at: 22))

        let hostRequest = UUID()
        host.submitWriteLease(.acquire(hostRequest, paths: ["Sources/Main.ada"]), at: 23)
        #expect(host.writeLeaseResult(for: hostRequest)?.state == .queued)
        host.disconnected(second, at: 24)
        deliver(try drain(&host, at: 24), to: &anna)
        #expect(host.writeLeaseResult(for: hostRequest)?.state == .granted)
        #expect(anna.editLocks?.leases.map(\.peer) == [owner])
    }
}
