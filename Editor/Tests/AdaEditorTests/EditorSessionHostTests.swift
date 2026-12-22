import Foundation
import Testing

@testable import AdaEditor

@Suite("Native session host")
struct EditorSessionHostTests {
    private let owner = UUID()
    private let anna = UUID()
    private let mia = UUID()

    private func project(_ source: String, includesDoc: Bool) -> EditorSessionProject {
        var files = ["Sources/Main.ada": Data(source.utf8)]
        if includesDoc { files["README.md"] = Data("Shared document".utf8) }
        return .init(title: "Project", files: files)
    }

    private func makeHost() throws -> EditorSessionHost {
        try EditorSessionHost(peer: owner, name: "Host", expiresAt: 7_200, project: project("initial", includesDoc: true))
    }

    private func drain(_ host: inout EditorSessionHost, at now: TimeInterval) throws -> [EditorSessionPacer.Outgoing] {
        var frames: [EditorSessionPacer.Outgoing] = []
        while let outgoing = try host.next(at: now) { frames.append(outgoing) }
        return frames
    }

    private func requestJoin(_ peer: UUID, _ label: String, editing: Bool = false, with host: inout EditorSessionHost) -> EditorSessionGuest {
        var guest = EditorSessionGuest(peerID: peer, name: label, editing: editing)
        guest.connected(host: owner)
        for hello in guest.outgoing { host.receive(hello, from: peer, at: 0) }
        guest.outgoing.removeAll()
        return guest
    }

    private func deliver(_ frames: [EditorSessionPacer.Outgoing], to guest: inout EditorSessionGuest) {
        for message in frames where message.recipient == guest.peerID {
            guest.receive(from: owner, payload: message.frame)
        }
    }

    @Test("the host decodes portable lease requests")
    func decodesLeaseRequests() throws {
        let request = UUID().uuidString
        let paths = ["Sources/Main.ada", "Docs/Design.md"]
        let acquire = try JSONSerialization.data(withJSONObject: [
            "v": 1, "type": "edit.acquire", "request": request, "paths": paths
        ])
        let renew = try JSONSerialization.data(withJSONObject: [
            "v": 1, "type": "edit.renew", "request": request, "generation": 1
        ])
        let cancel = try JSONSerialization.data(withJSONObject: [
            "v": 1, "type": "edit.release", "request": request
        ])
        let release = try JSONSerialization.data(withJSONObject: [
            "v": 1, "type": "edit.release", "request": request, "generation": 1
        ])

        #expect(EditorSessionHostWire.decodeGuest(acquire) != nil)
        #expect(EditorSessionHostWire.decodeGuest(renew) != nil)
        #expect(EditorSessionHostWire.decodeGuest(cancel) != nil)
        #expect(EditorSessionHostWire.decodeGuest(release) != nil)
    }

    @Test("project sharing begins only after admission")
    func admitsIndividualGuest() throws {
        var host = try makeHost()
        var guest = requestJoin(anna, "Anna", with: &host)

        #expect(host.waiting[anna] == "Anna")
        #expect(try drain(&host, at: 0).isEmpty)
        #expect(guest.project == nil)
        host.admit(anna, at: 1)
        deliver(try drain(&host, at: 1), to: &guest)

        #expect(guest.state == .live)
        #expect(guest.project == project("initial", includesDoc: true))
        #expect(guest.participants[owner]?.isHost == true)
        #expect(host.waiting.isEmpty)
    }

    @Test("decline sends no files, and another guest can join")
    func declineKeepsOtherGuest() throws {
        var host = try makeHost()
        var first = requestJoin(anna, "Anna", with: &host)
        var second = requestJoin(mia, "Mia", with: &host)

        host.decline(anna, at: 1)
        host.admit(mia, at: 1)
        let frames = try drain(&host, at: 1)
        #expect(frames.allSatisfy { $0.recipient != anna || $0.kind == .control })
        deliver(frames, to: &first)
        deliver(frames, to: &second)
        #expect(first.endReason == .declined)
        #expect(second.state == .live)
        #expect(host.participants[anna] == nil)
    }

    @Test("saved changes update both guests and only transmit changed and removed paths")
    func publishesDelta() throws {
        var host = try makeHost()
        var first = requestJoin(anna, "Anna", with: &host)
        var second = requestJoin(mia, "Mia", with: &host)
        host.admit(anna, at: 1)
        host.admit(mia, at: 1)
        let start = try drain(&host, at: 1)
        deliver(start, to: &first)
        deliver(start, to: &second)

        let changed = project("changed", includesDoc: false)
        host.offer(changed)
        let frames = try drain(&host, at: 2)
        let headers = frames.compactMap { EditorSessionMessage.decode($0.frame) }.compactMap { message -> [String]? in
            guard case let .files(isFirst, revision, _, files, removed) = message else {
                return nil
            }
            #expect(!isFirst)
            #expect(revision == 2)
            #expect(removed == ["README.md"])
            return files.map(\.path)
        }
        #expect(headers == [["Sources/Main.ada"], ["Sources/Main.ada"]])
        deliver(frames, to: &first)
        deliver(frames, to: &second)
        #expect(first.project == changed)
        #expect(second.project == changed)
    }

    @Test("forwarded presence uses the relay source and removal affects one guest")
    func trustsRelaySource() throws {
        var host = try makeHost()
        var first = requestJoin(anna, "Anna", with: &host)
        var second = requestJoin(mia, "Mia", with: &host)
        host.admit(anna, at: 1)
        host.admit(mia, at: 1)
        let start = try drain(&host, at: 1)
        deliver(start, to: &first)
        deliver(start, to: &second)

        let pose = EditorSessionPresence(
            scene: "Assets/Scenes/Main.ascn",
            camera: .init(position: [1, 2, 3], rotation: [0, 0, 0, 1]),
            playing: false,
            sequence: 1
        )
        host.receive(EditorSessionMessage.presenceData(pose, from: owner), from: anna, at: 2)
        deliver(try drain(&host, at: 2), to: &second)
        #expect(second.participants[anna]?.presence == pose)
        #expect(second.participants[owner]?.presence == nil)

        host.remove(anna, at: 3)
        let removal = try drain(&host, at: 3)
        deliver(removal, to: &first)
        deliver(removal, to: &second)
        #expect(first.endReason == .removed)
        #expect(second.state == .live)
        #expect(second.participants[anna] == nil)
    }

    @Test("a recreated file retires its previous guest buffer, holder and waiters")
    func recreatesSharedFile() throws {
        let path = "README.md"
        let paths = [path, "Sources/Main.ada"]
        var host = try EditorSessionHost(peer: owner, name: "Host", expiresAt: 7_200, project: project("initial", includesDoc: true), editing: true)
        var guest = requestJoin(anna, "Anna", editing: true, with: &host)
        host.admit(anna, at: 1)
        deliver(try drain(&host, at: 1), to: &guest)
        guest.openText(path: path)
        for message in guest.outgoing { host.receive(message, from: anna, at: 2) }
        guest.outgoing.removeAll()
        deliver(try drain(&host, at: 2), to: &guest)
        #expect(guest.textDocument(path: path)?.text == "Shared document")

        let held = UUID()
        let queued = UUID()
        host.submitWriteLease(.acquire(held, paths: paths), at: 3)
        let generation = try #require(host.writeLeaseResult(for: held)?.generation)
        let submitted = guest.submitWriteLease(.acquire(queued, paths: [path]))
        #expect(submitted)
        for message in guest.outgoing { host.receive(message, from: anna, at: 3) }
        guest.outgoing.removeAll()
        deliver(try drain(&host, at: 3), to: &guest)
        #expect(guest.writeLeaseResults[queued]?.state == .queued)

        host.offer(project("initial", includesDoc: false))
        deliver(try drain(&host, at: 4), to: &guest)
        #expect(guest.textDocument(path: path) == nil)
        guest.openText(path: path)
        #expect(guest.outgoing.isEmpty)
        #expect(host.writeLeaseResult(for: held)?.reason == .canceled)
        #expect(guest.writeLeaseResults[queued]?.reason == .canceled)

        var recreated = project("initial", includesDoc: false)
        recreated.files[path] = Data("Replacement document".utf8)
        host.offer(recreated)
        deliver(try drain(&host, at: 5), to: &guest)
        #expect(!host.authorizesWriteLease(paths, from: owner, request: held, generation: generation, at: 5))
        guest.openText(path: path)
        for message in guest.outgoing { host.receive(message, from: anna, at: 6) }
        deliver(try drain(&host, at: 6), to: &guest)
        #expect(guest.textDocument(path: path)?.text == "Replacement document")
    }

    @Test("the host ends the session at expiry")
    func expires() throws {
        var host = try makeHost()
        var guest = requestJoin(anna, "Anna", with: &host)
        host.admit(anna, at: 1)
        deliver(try drain(&host, at: 1), to: &guest)
        deliver(try drain(&host, at: 7_200), to: &guest)
        #expect(host.endReason == .expired)
        #expect(guest.state.isOver)
    }
}
