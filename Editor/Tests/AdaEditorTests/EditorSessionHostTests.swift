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

    private func requestJoin(_ peer: UUID, _ label: String, with host: inout EditorSessionHost) -> EditorSessionGuest {
        var guest = EditorSessionGuest(peerID: peer, name: label)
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
            guard case let .files(isFirst, revision, _, files, removed) = message else { return nil }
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
