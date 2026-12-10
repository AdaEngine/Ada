import Crypto
import Foundation
import Testing

@testable import AdaEditor

@Suite("Collaboration session guest")
struct EditorSessionTests {
    private let host = UUID()
    private let me = UUID()

    private func json(_ value: [String: Any]) -> Data {
        var value = value
        value["v"] = 1
        return (try? JSONSerialization.data(withJSONObject: value)) ?? Data()
    }

    private func meta(_ path: String, _ data: Data) -> [String: Any] {
        ["path": path, "size": data.count, "sha256": SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()]
    }

    private func chunk(_ revision: Int, _ path: String, _ index: Int, _ data: Data) -> Data {
        let header = json(["type": "snapshot.chunk", "revision": revision, "path": path, "index": index])
        var frame = Data([1])
        let length = UInt32(header.count)
        frame.append(contentsOf: [24, 16, 8, 0].map { UInt8((length >> $0) & 255) })
        frame.append(header)
        frame.append(data)
        return frame
    }

    private func files(_ type: String, _ revision: Int, _ contents: [String: Data], removed: [String] = []) -> Data {
        json(["type": type, "revision": revision, "title": "Game", "files": contents.map { meta($0.key, $0.value) }, "removed": removed])
    }

    private func guest() -> EditorSessionGuest {
        var guest = EditorSessionGuest(peerID: me, name: "Anna")
        guest.connected(host: host)
        return guest
    }

    private func deliver(_ payloads: [Data], to guest: inout EditorSessionGuest) {
        for payload in payloads {
            guest.receive(from: host, payload: payload)
        }
    }

    @Test func asksToJoinAndGetsNothingUntilAdmitted() {
        var guest = guest()
        #expect(guest.state == .waiting)
        #expect(guest.project == nil)
        #expect(guest.outgoing.count == 1)
        guest.publish(camera: .init(position: [0, 0, 0], rotation: [0, 0, 0, 1]), scene: "Assets/Main.ascn")
        #expect(guest.outgoing.count == 1, "no presence before the project arrives")
    }

    @Test func assemblesChunksDeliveredOutOfOrder() {
        var guest = guest()
        let big = Data(repeating: 7, count: EditorSessionAssembler.chunkBytes * 2 + 5)
        let step = EditorSessionAssembler.chunkBytes
        let later = Data("// later".utf8)
        deliver([
            // An update overtakes the snapshot it updates, and data overtakes admission.
            files("files.changed", 2, ["Sources/Late.ada": later]),
            chunk(2, "Sources/Late.ada", 0, later),
            chunk(1, "Assets/big.bin", 2, big.subdata(in: (step * 2)..<big.count)),
            files("snapshot.begin", 1, ["Assets/big.bin": big]),
            chunk(1, "Assets/big.bin", 0, big.subdata(in: 0..<step)),
            chunk(1, "Assets/big.bin", 1, big.subdata(in: step..<(step * 2))),
            json(["type": "admit", "id": me.uuidString])
        ], to: &guest)

        #expect(guest.state == .live)
        #expect(guest.project?.files == ["Assets/big.bin": big, "Sources/Late.ada": later])
    }

    @Test func rejectsContentThatDoesNotMatchItsHash() {
        var guest = guest()
        let data = Data("abc".utf8)
        deliver([files("snapshot.begin", 1, ["Sources/A.ada": data]), chunk(1, "Sources/A.ada", 0, Data("abd".utf8))], to: &guest)
        #expect(guest.state == .failed)
        #expect(guest.project == nil)
    }

    @Test(arguments: [
        "../escape.ada", "Sources/../../x.ada", "/etc/passwd", "C:/x.ada", "Sources\\x.ada",
        "Assets/NUL.png", "Assets/com1.json", "Assets/a./b.png", "Assets/tool.exe", "Sources/a.swift",
        ".ada/credentials.json", "Assets//a.png"
    ])
    func rejectsUnsafePaths(_ path: String) {
        #expect(!EditorSessionPath.isValid(path))
    }

    @Test(arguments: [".ada/project.json", "README.md", "Sources/Game.ada", "Assets/Scenes/Main.ascn", "Assets/Characters/Mannequin.glb", "Docs/notes.txt", ".ada/skills/game/SKILL.md"])
    func acceptsPortablePaths(_ path: String) {
        #expect(EditorSessionPath.isValid(path))
    }

    @Test func refusesOversizedDeclarationsBeforeData() {
        var guest = guest()
        let declared = (0..<5).map { ["path": "Assets/\($0).bin", "size": 15 * 1024 * 1024, "sha256": ""] as [String: Any] }
        guest.receive(from: host, payload: json(["type": "snapshot.begin", "revision": 1, "title": "x", "files": declared, "removed": [String]()]))
        #expect(guest.state == .failed)
    }

    @Test func ignoresEveryoneButTheHost() {
        var guest = guest()
        guest.receive(from: UUID(), payload: json(["type": "decline"]))
        #expect(guest.state == .waiting)
    }

    @Test func showsOthersAndDropsThemWhenTheSessionEnds() {
        var guest = guest()
        let data = Data("a".utf8)
        let camera: [String: Any] = ["position": [1, 2, 3], "rotation": [0, 0, 0, 1]]
        deliver([
            json(["type": "presence", "from": host.uuidString, "scene": "Assets/Main.ascn", "camera": camera, "selected": NSNull(), "playing": false, "sequence": 1]),
            json(["type": "roster", "version": 1, "participants": [
                ["id": host.uuidString, "name": "Host\u{202E}", "color": "#8b80f9", "host": true],
                ["id": me.uuidString, "name": "Anna", "color": "#4fc3a1", "host": false]
            ]]),
            files("snapshot.begin", 1, ["Sources/A.ada": data]),
            chunk(1, "Sources/A.ada", 0, data)
        ], to: &guest)
        #expect(guest.participants[host]?.name == "Host")
        #expect(guest.participants[host]?.presence?.camera.position == [1, 2, 3])
        #expect(guest.participants[me] == nil)
        #expect(guest.ownColor == "#4fc3a1")

        guest.receive(from: host, payload: json(["type": "remove", "reason": "ended"]))
        #expect(guest.state == .ended)
        #expect(guest.project == nil)
        #expect(guest.participants.isEmpty)
    }

    @Test func linksCarryOnlyACode() {
        #expect(EditorSessionInvite(url: URL(string: "adaeditor://session/join?code=k7qm-4zpx")!)?.code == "K7QM4ZPX")
        #expect(EditorSessionInvite(url: URL(string: "adaeditor://session/join?code=K7QM4ZPX&server=https://evil.example")!)?.formattedCode == "K7QM-4ZPX")
        for link in ["adaeditor://session/join?code=short", "adaeditor://community/join?code=K7QM4ZPX", "https://session/join?code=K7QM4ZPX", "adaeditor://session/other?code=K7QM4ZPX"] {
            #expect(EditorSessionInvite(url: URL(string: link)!) == nil, "\(link)")
        }
    }

    @Test func readsSessionInvitesFromWindowsLaunchArguments() {
        let link = "adaeditor://session/join?code=k7qm-4zpx"
        #expect(EditorSessionInvite.fromLaunchArguments(["AdaEditor.exe", "--cloud-callback=" + link])?.code == "K7QM4ZPX")
        #expect(EditorSessionInvite.fromLaunchArguments(["AdaEditor.exe", link])?.code == "K7QM4ZPX")
        #expect(EditorSessionInvite.fromLaunchArguments(["AdaEditor.exe", "--cloud-callback=adaeditor://cloud/callback?code=abc"]) == nil)
    }
}
