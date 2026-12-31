import Foundation
import Testing

@testable import AdaEditor

@Suite("Peer and direction grants", .serialized)
@MainActor
struct SystemPluginSocketTests {
    private func setup(_ test: SystemPluginTestProject) throws -> (String, URL, [String]) {
        let ports = try test.fixture("peers.py", arguments: ["--random"]).split(separator: " ").map(String.init)
        try #require(ports.count == 5)
        let changes = ports.enumerated().map { ("\"port\": \(39_051 + $0.offset)", "\"port\": \($0.element)") }
        let id = try test.install("SystemProbe", changes: changes)
        // The socket actions do not launch this slot.
        let executable = test.output.appendingPathComponent("unused.exe")
        try FileManager.default.copyItem(at: SystemPluginTestProject.python.resolvingSymlinksInPath(), to: executable)
        return (id, executable, ports)
    }

    @Test func clientsAndServers() async throws {
        let test = try SystemPluginTestProject()
        defer { test.close() }
        let (id, executable, ports) = try setup(test)
        let panel = try await test.enable(id, selecting: ["probe": executable])
        let context = panel.session.context
        for action in ["wrongDirection", "missing"] {
            context.perform(action)
            try await test.wait(panel, for: "denied")
        }
        for action in ["tcp", "udp", "web", "listen", "bindPort"] {
            context.perform(action)
            if action == "listen" || action == "bindPort" {
                try await test.wait(panel, for: "Listening")
                let sent = try test.fixture("peers.py", arguments: [
                    "--send", action == "listen" ? "tcp" : "udp", "--port", ports[action == "listen" ? 3 : 4]
                ])
                #expect(sent == "sent")
            }
            try await test.wait(panel, for: "Closed")
            #expect(context.value("output")?.string == "Frame verified")
        }
    }

    @Test func revokeFreesBoundPorts() async throws {
        let test = try SystemPluginTestProject()
        defer { test.close() }
        let (id, executable, _) = try setup(test)
        for _ in 0..<10 {
            let panel = try await test.enable(id, selecting: ["probe": executable])
            panel.session.context.perform("listen")
            try await test.wait(panel, for: "Listening")
            panel.session.context.perform("cancel")
            try await test.wait(panel, for: "cancelled")
            panel.session.context.perform("bindPort")
            try await test.wait(panel, for: "Listening")
            test.host.disable(id)
            try await Task.sleep(for: .milliseconds(50))
            #expect(panel.isRetired)
            #expect(panel.session.context.value("status")?.string == "Listening")
        }
    }

    @Test func unsafeDeclarations() {
        typealias Peer = EditorSystemManifest.Peer
        for peer in [
            Peer(id: "a", transport: .tcp, direction: .listen, host: "0.0.0.0", port: 80, path: nil),
            Peer(id: "a", transport: .udp, direction: .bind, host: "localhost", port: 80, path: nil),
            Peer(id: "a", transport: .tcp, direction: .connect, host: "127.1", port: 80, path: nil),
            Peer(id: "a", transport: .tcp, direction: .connect, host: "127.0.0.1", port: 0, path: nil),
            Peer(id: "a", transport: .ws, direction: .connect, host: "test.invalid", port: 80, path: "/"),
            Peer(id: "a", transport: .wss, direction: .connect, host: "test.invalid", port: 443, path: "//other.invalid"),
            Peer(id: "a", transport: .wss, direction: .connect, host: "test.invalid", port: 443, path: "/\r\nInjected:1")
        ] {
            #expect(throws: (any Error).self) { try peer.validate() }
        }
    }
}
