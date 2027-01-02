#if canImport(Network) || os(Windows) || os(Android) || os(Linux)
import Foundation
#if canImport(Network)
import Network
#else
import CWindowsPlayer
#endif
import Observation

/// A foreground-only host with one paired editor. Pairing expires on disconnect.
@Observable @MainActor
public final class PlayerHost {
    public private(set) var code = String(Int.random(in: 100000...999999))
    public enum Phase: String, Sendable {
        case starting = "Starting…"
        case ready = "Waiting for Ada Studio"
        case pairing = "Connecting…"
        case connected = "Connected to Ada Studio"
        case loading = "Loading game…"
        case running = "Running"
        case failed = "Could not start Ada Mirror."
        case deploymentFailed = "Could not start the game."
    }
    public private(set) var phase: Phase = .starting
    public var status: String { phase.rawValue }
    public private(set) var port: UInt16?
    public private(set) var pairingID: UUID?
    public var isPaired: Bool { pairingID != nil }
    public var onPair: (() -> Void)?
    public var onDeploy: ((PlayerProjectSnapshot) async throws -> Void)?
    public var onStop: (() -> Void)?
    #if canImport(Network)
    @ObservationIgnored private var listener: NWListener?
    #else
    @ObservationIgnored private var listener: SocketPlayerListener?
    #endif
    @ObservationIgnored private var connection: PlayerConnection?
    @ObservationIgnored private var session: Task<Void, Never>?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var deployment: Task<Void, Never>?
    @ObservationIgnored private var deploymentID: UUID?

    public init() {}

    public func start(name: String) throws {
        guard listener == nil else { return }
        phase = .starting
        #if canImport(Network)
        let listener = try NWListener(using: .tcp)
        self.listener = listener
        listener.service = .init(name: name, type: PlayerConnection.serviceType)
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            Task { @MainActor in
                guard let self, let listener, self.listener === listener else { return }
                switch state {
                case .ready:
                    self.port = listener.port?.rawValue
                    if self.connection == nil { self.phase = .ready }
                case .failed: self.shutdown(); self.phase = .failed
                #if os(visionOS)
                case .waiting(.posix(.EPERM)), .waiting(.dns(-65570)):
                    self.shutdown()
                    self.phase = .failed
                #endif
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self, weak listener] incoming in
            Task { @MainActor in
                guard let self, let listener, self.listener === listener else { incoming.cancel(); return }
                self.accept(incoming)
            }
        }
        listener.start(queue: .main)
        #else
        let listener = try SocketPlayerListener { [weak self] in self?.accept($0) }
        self.listener = listener
        port = listener.port
        phase = .ready
        #endif
    }

    public func shutdown() {
        listener?.cancel()
        listener = nil
        port = nil
        disconnect()
    }

    public func disconnect() {
        cancelDeployment()
        session?.cancel()
        session = nil
        timeout?.cancel()
        timeout = nil
        connection?.cancel()
        connection = nil
        pairingID = nil
        onStop?()
        let previous = code
        repeat { code = String(Int.random(in: 100000...999999)) } while code == previous
        phase = port == nil ? .starting : .ready
    }

    public func send(_ message: PlayerMessage) async throws {
        guard isPaired, let connection else { return }
        try await connection.send(message)
    }

    /// Stops local play and keeps the editor paired. The same status is sent for a remote Stop.
    public func stopGame() async {
        guard phase == .running, let connection else { return }
        do {
            try await stopGame(on: connection)
        } catch {
            if self.connection === connection { disconnect() }
        }
    }

    public func reportGameFailure(_ message: String) async {
        guard phase == .running, let connection else { return }
        phase = .deploymentFailed
        onStop?()
        do {
            try await connection.send(PlayerMessage(.failure, text: message))
        } catch {
            if self.connection === connection { disconnect() }
        }
    }

    private func stopGame(on channel: PlayerConnection) async throws {
        let retiring = deployment
        cancelDeployment()
        phase = .connected
        onStop?()
        await retiring?.value
        guard connection === channel else { return }
        try await channel.send(PlayerMessage(.status, text: "stopped"))
    }

    #if canImport(Network)
    private func accept(_ incoming: NWConnection) {
        guard connection == nil else { incoming.cancel(); return }
        let channel = PlayerConnection(incoming)
        accept(channel)
    }
    #else
    private func accept(_ incoming: UInt) {
        guard connection == nil else { ada_player_close(incoming); return }
        accept(PlayerConnection(socket: incoming))
    }
    #endif

    @concurrent private static func validate(_ project: PlayerProjectSnapshot) async throws {
        try project.validate()
    }

    private func accept(_ channel: PlayerConnection) {
        connection = channel
        phase = .pairing
        channel.start()
        timeout = Task { [weak self, weak channel] in
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            guard let self, self.connection === channel, !self.isPaired else { return }
            self.disconnect()
        }
        session = Task { [weak self] in
            do {
                let hello = try await channel.receive(maximumBytes: 4096)
                guard let self, self.connection === channel else { return }
                guard hello.kind == .pair, hello.text == self.code else {
                    throw PlayerConnectError.invalid("Incorrect pairing code.")
                }
                self.timeout?.cancel()
                try await channel.send(PlayerMessage(.paired))
                guard self.connection === channel else { return }
                self.pairingID = UUID()
                self.onPair?()
                self.phase = .connected
                while !Task.isCancelled {
                    let message = try await channel.receive()
                    guard self.connection === channel else { return }
                    switch message.kind {
                    case .deploy:
                        guard let project = message.project else { throw PlayerConnectError.invalid("Missing project.") }
                        guard self.phase != .loading, self.deployment?.isCancelled != true else {
                            try await channel.send(PlayerMessage(.failure, text: "Wait for the current deployment to finish."))
                            continue
                        }
                        self.deploy(project, on: channel)
                    case .stop:
                        try await self.stopGame(on: channel)
                    default: throw PlayerConnectError.invalid("Unexpected player command.")
                    }
                }
            } catch {
                guard let self, self.connection === channel else { return }
                try? await channel.send(PlayerMessage(.failure, text: error.localizedDescription))
                guard self.connection === channel else { return }
                self.disconnect()
            }
        }
    }

    private func cancelDeployment() {
        deployment?.cancel()
    }

    private func deploy(_ project: PlayerProjectSnapshot, on channel: PlayerConnection) {
        let replacingGame = phase == .running
        let previousDeployment = deployment
        cancelDeployment()
        phase = .loading
        let id = UUID()
        deploymentID = id
        deployment = Task { [weak self] in
            defer {
                if let self, self.deploymentID == id {
                    self.deployment = nil
                    self.deploymentID = nil
                }
            }
            await previousDeployment?.value
            guard !Task.isCancelled else { return }
            do {
                try await Self.validate(project)
                guard let self, self.deploymentID == id, !Task.isCancelled else { return }
                guard let install = self.onDeploy else { throw PlayerConnectError.invalid("Player runtime is unavailable.") }
                try await install(project)
                guard self.deploymentID == id, !Task.isCancelled else { return }
                self.phase = .running
                try await channel.send(PlayerMessage(.status, text: "running"))
            } catch {
                guard let self, self.deploymentID == id, !Task.isCancelled else { return }
                if replacingGame { self.onStop?() }
                self.phase = .deploymentFailed
                do {
                    try await channel.send(PlayerMessage(.failure, text: error.localizedDescription))
                } catch {
                    if self.deploymentID == id { self.disconnect() }
                }
            }
        }
    }
}
#endif
