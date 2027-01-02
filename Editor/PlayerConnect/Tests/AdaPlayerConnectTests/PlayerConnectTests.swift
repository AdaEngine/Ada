import Foundation
#if canImport(Network)
import Network
#endif
import Testing
@testable import AdaPlayerConnect

@Suite("AdaPlayer protocol and deployment", .serialized)
struct PlayerConnectTests {
    private func snapshot(_ value: String = "first") -> PlayerProjectSnapshot {
        PlayerProjectSnapshot(files: [
            .init(path: ".ada/project.json", data: Data("{}".utf8)),
            .init(path: "Assets/hello.txt", data: Data(value.utf8))
        ])
    }

    @Test func installsFreshProjectsWithoutStaleFiles() throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: parent) }
        let first = try snapshot().install(in: parent)
        let second = try snapshot("second").install(in: parent)
        #expect(first != second)
        #expect(try String(contentsOf: first.appendingPathComponent("Assets/hello.txt"), encoding: .utf8) == "first")
        #expect(try String(contentsOf: second.appendingPathComponent("Assets/hello.txt"), encoding: .utf8) == "second")
    }

    @Test(arguments: ["../escape", "/tmp/escape", "a/../../x", "a//b", "a/./b", "a\\b", "a:b", "a\0b"])
    func rejectsInvalidPaths(_ path: String) {
        #expect(throws: PlayerConnectError.self) { try PlayerProjectSnapshot.validatePath(path) }
    }

    @Test(arguments: ["Assets/HELLO.txt", "Assets/hello.txt/child"])
    func rejectsFilesystemAliases(_ path: String) {
        let project = PlayerProjectSnapshot(files: snapshot().files + [.init(path: path, data: Data())])
        #expect(throws: PlayerConnectError.self) { try project.validate() }
    }

    @Test func rejectsMissingMetadataAndOversizedProjects() {
        #expect(throws: PlayerConnectError.self) { try PlayerProjectSnapshot(files: []).validate() }
        let large = PlayerProjectSnapshot(files: snapshot().files + [.init(path: "big", data: Data(count: PlayerProjectSnapshot.maximumBytes))])
        #expect(throws: PlayerConnectError.self) { try large.validate() }
    }

    #if os(Windows)
    @Test @MainActor func nativeDiscoveryCanRestartWithoutStaleDeliveries() async throws {
        let browser = PlayerBrowser()
        for _ in 0..<20 {
            browser.start()
            try await Task.sleep(for: .milliseconds(10))
            browser.stop()
            #expect(browser.devices.isEmpty)
        }
    }
    #endif

    @Test @MainActor func realConnectionPairsDeploysRestartsStopsAndDisconnects() async throws {
        let host = PlayerHost()
        var deployments: [PlayerProjectSnapshot] = []
        var stops = 0
        host.onDeploy = { deployments.append($0) }
        host.onStop = { stops += 1 }
        try host.start(name: "AdaPlayer tests")
        defer { host.shutdown() }
        let port = try await listeningPort(host)
        let client = PlayerConnection(endpoint: PlayerEndpoint(host: "127.0.0.1", port: port))
        client.start()
        let deadline = Task { try? await Task.sleep(for: .seconds(10)); if !Task.isCancelled { client.cancel() } }
        defer { deadline.cancel(); client.cancel() }
        try await client.send(PlayerMessage(.pair, text: host.code))
        #expect(try await client.receive().kind == .paired)
        try await client.send(PlayerMessage(.deploy, project: snapshot()))
        #expect(try await client.receive().text == "running")
        try await client.send(PlayerMessage(.deploy, project: snapshot("second")))
        #expect(try await client.receive().text == "running")
        #expect(deployments.count == 2)
        try await host.send(PlayerMessage(.log, text: "game log"))
        #expect(try await client.receive().text == "game log")
        try await client.send(PlayerMessage(.stop))
        #expect(try await client.receive().text == "stopped")
        #expect(stops == 1)
        let pairing = try #require(host.pairingID)
        try await client.send(PlayerMessage(.deploy, project: snapshot("third")))
        #expect(try await client.receive().text == "running")
        #expect(host.pairingID == pairing)
        client.cancel()
        for _ in 0..<100 where host.isPaired { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!host.isPaired)
        #expect(stops == 2)
    }

    @Test @MainActor func localStopKeepsPairingAndReportsStopped() async throws {
        let host = PlayerHost()
        var stops = 0
        host.onDeploy = { _ in }
        host.onStop = { stops += 1 }
        try host.start(name: "Ada Mirror local stop")
        defer { host.shutdown() }
        let port = try await listeningPort(host)
        let client = PlayerConnection(endpoint: PlayerEndpoint(host: "127.0.0.1", port: port))
        client.start()
        let deadline = Task { try? await Task.sleep(for: .seconds(10)); if !Task.isCancelled { client.cancel() } }
        defer { deadline.cancel(); client.cancel() }
        try await client.send(PlayerMessage(.pair, text: host.code))
        #expect(try await client.receive().kind == .paired)
        try await client.send(PlayerMessage(.deploy, project: snapshot()))
        #expect(try await client.receive().text == "running")
        let pairing = try #require(host.pairingID)

        await host.stopGame()
        try #require(host.phase == .connected, "Local Stop must return to paired idle")
        #expect(try await client.receive().text == "stopped")
        #expect(host.pairingID == pairing)
        #expect(stops == 1)

        try await client.send(PlayerMessage(.deploy, project: snapshot("restart")))
        #expect(try await client.receive().text == "running")
    }

    @Test @MainActor func disconnectReturnsToReadyAndRetiresTheCode() async throws {
        let host = PlayerHost()
        try host.start(name: "Mirror")
        defer { host.shutdown() }
        let port = try await listeningPort(host)
        let code = host.code
        let client = PlayerConnection(endpoint: PlayerEndpoint(host: "127.0.0.1", port: port))
        client.start()
        defer { client.cancel() }
        try await client.send(PlayerMessage(.pair, text: code))
        #expect(try await client.receive().kind == .paired)
        host.disconnect()
        #expect(host.pairingID == nil)
        #expect(host.status == "Waiting for Ada Studio")
        #expect(host.code != code)
        #expect(host.port == port)
        #expect(!host.isPaired)
        let stale = PlayerConnection(endpoint: PlayerEndpoint(host: "127.0.0.1", port: port))
        stale.start()
        defer { stale.cancel() }
        try await stale.send(PlayerMessage(.pair, text: code))
        #expect(try await stale.receive().kind == .failure)
        host.shutdown()
        #expect(host.port == nil)
    }

    @Test @MainActor func stopCancelsInFlightDeployment() async throws {
        let host = PlayerHost()
        var started = false
        var finished = false
        host.onDeploy = { _ in
            started = true
            try await Task.sleep(for: .milliseconds(500))
            finished = true
        }
        try host.start(name: "Ada Mirror cancellation")
        defer { host.shutdown() }
        let port = try await listeningPort(host)
        let client = PlayerConnection(endpoint: PlayerEndpoint(host: "127.0.0.1", port: port))
        client.start()
        let deadline = Task { try? await Task.sleep(for: .seconds(10)); if !Task.isCancelled { client.cancel() } }
        defer { deadline.cancel(); client.cancel() }
        try await client.send(PlayerMessage(.pair, text: host.code))
        #expect(try await client.receive().kind == .paired)
        try await client.send(PlayerMessage(.deploy, project: snapshot()))
        for _ in 0..<100 where !started { try await Task.sleep(for: .milliseconds(10)) }
        try #require(started)

        try await client.send(PlayerMessage(.stop))
        try #require(try await client.receive().text == "stopped", "Studio Stop must retire the in-flight deployment")
        #expect(host.phase == .connected)
        #expect(!finished)
        #expect(host.isPaired)
        host.onDeploy = { _ in }
        try await client.send(PlayerMessage(.deploy, project: snapshot("retry")))
        #expect(try await client.receive().text == "running")
    }

    @Test @MainActor func rejectsUnpairedDeploymentAndWrongCode() async throws {
        let host = PlayerHost()
        var deployed = false
        host.onDeploy = { _ in deployed = true }
        try host.start(name: "AdaPlayer authentication tests")
        defer { host.shutdown() }
        let port = try await listeningPort(host)
        for message in [PlayerMessage(.pair, text: "wrong"), PlayerMessage(.deploy, project: snapshot())] {
            let client = PlayerConnection(endpoint: PlayerEndpoint(host: "127.0.0.1", port: port))
            client.start()
            let deadline = Task { try? await Task.sleep(for: .seconds(10)); if !Task.isCancelled { client.cancel() } }
            defer { deadline.cancel(); client.cancel() }
            try await client.send(message)
            #expect(try await client.receive().kind == .failure)
            #expect(!deployed)
            // Allow the server's failure response to finish before attempting a new session.
            try await Task.sleep(for: .milliseconds(30))
        }
    }

    @Test @MainActor func failedDeploymentKeepsSessionUsable() async throws {
        let host = PlayerHost()
        var attempts = 0
        var retired = 0
        host.onStop = { retired += 1 }
        host.onDeploy = { _ in
            attempts += 1
            if attempts == 1 { throw PlayerConnectError.invalid("Invalid scene") }
        }
        try host.start(name: "AdaPlayer recovery tests")
        defer { host.shutdown() }
        let port = try await listeningPort(host)
        let client = PlayerConnection(endpoint: PlayerEndpoint(host: "127.0.0.1", port: port))
        client.start()
        let deadline = Task { try? await Task.sleep(for: .seconds(10)); if !Task.isCancelled { client.cancel() } }
        defer { deadline.cancel(); client.cancel() }
        try await client.send(PlayerMessage(.pair, text: host.code))
        #expect(try await client.receive().kind == .paired)
        try await client.send(PlayerMessage(.deploy, project: snapshot()))
        #expect(try await client.receive().text == "Invalid scene")
        try await client.send(PlayerMessage(.deploy, project: snapshot()))
        #expect(try await client.receive().text == "running")
        let pairing = try #require(host.pairingID)
        try await client.send(PlayerMessage(.deploy, project: PlayerProjectSnapshot(files: [])))
        #expect(try await client.receive().kind == .failure)
        #expect(host.phase == .deploymentFailed)
        #expect(retired == 1)
        try await client.send(PlayerMessage(.deploy, project: snapshot("retry")))
        #expect(try await client.receive().text == "running")
        #expect(host.pairingID == pairing)
    }

    @MainActor private func listeningPort(_ host: PlayerHost) async throws -> UInt16 {
        for _ in 0..<100 {
            if let value = host.port { return value }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw PlayerConnectError.invalid("Listener failed to start: \(host.status)")
    }
}
