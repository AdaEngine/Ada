import AdaMultiplayer
import Foundation
import Observation

@MainActor
@Observable
final class EditorSessionController {
    static let shared = EditorSessionController()

    enum Notice: Equatable {
        case alreadyInSession
        case saveProject
        case unsupportedProject
        case projectLimits
        case invalidProject
        case end(EditorSessionEndReason)
    }

    private(set) var ownerProject: URL?
    private(set) var hosting = false
    private(set) var invite: EditorSessionInvite?
    private(set) var skippedFiles = 0
    private(set) var requests: [UUID: String] = [:]
    private(set) var participants: [EditorSessionParticipant] = []
    private(set) var transferProgress: [UUID: Double] = [:]
    private(set) var following: UUID?
    var notice: Notice?

    @ObservationIgnored private var lease: UUID?
    @ObservationIgnored private var host: EditorSessionHost?
    @ObservationIgnored private var watcher: EditorProjectFileWatcher?
    @ObservationIgnored private var hostTask: Task<Void, Never>?
    @ObservationIgnored private var filesTask: Task<Void, Never>?
    @ObservationIgnored private var publisher = EditorSessionPresencePublisher()
    @ObservationIgnored private var lastFollowedCamera: EditorSessionCamera?

    func reserve() -> UUID? {
        guard lease == nil else {
            notice = .alreadyInSession
            return nil
        }
        let token = UUID()
        lease = token
        notice = nil
        return token
    }

    func release(_ token: UUID) {
        guard lease == token else { return }
        lease = nil
    }

    func startHosting(project: URL?, name: String) {
        guard let project else { notice = .saveProject; return }
        guard let account = EditorCloudAccount.shared.accountID else { notice = .end(.notSignedIn); return }
        guard let server = URL(string: EditorCloudAccount.shared.server) else { notice = .end(.relayUnavailable); return }
        guard let token = reserve() else { return }
        ownerProject = project
        hosting = true
        notice = nil
        publisher = EditorSessionPresencePublisher()
        hostTask = Task { [weak self] in
            await self?.runHost(project: project, name: name, server: server, account: account, token: token)
        }
    }

    func endHosting(project: URL? = nil, reason: EditorSessionEndReason = .hostLeft) {
        guard hosting, project == nil || ownerProject == project else { return }
        if host == nil {
            hostTask?.cancel()
        } else {
            host?.end(reason, at: ProcessInfo.processInfo.systemUptime)
            refreshPublicState()
        }
    }

    func admit(_ guest: UUID) {
        host?.admit(guest, at: ProcessInfo.processInfo.systemUptime)
        refreshPublicState()
    }

    func decline(_ guest: UUID) {
        host?.decline(guest, at: ProcessInfo.processInfo.systemUptime)
        refreshPublicState()
    }

    func remove(_ guest: UUID) {
        host?.remove(guest, at: ProcessInfo.processInfo.systemUptime)
        refreshPublicState()
    }

    func follow(_ peer: UUID?) {
        following = following == peer ? nil : peer
        lastFollowedCamera = nil
    }

    func updateView(
        model: EditorSceneViewportModel, scene: String, selected: String?, playing: Bool, deltaTime: Float
    ) {
        guard host?.endReason == nil, host != nil else { return }
        var camera = EditorSessionViewportCamera.current(model)
        if let following, !playing {
            if let lastFollowedCamera, camera != lastFollowedCamera {
                follow(nil)
            } else if let pose = participants.first(where: { $0.id == following })?.presence, pose.scene == scene,
                      (pose.camera.zoom != nil) == (camera.zoom != nil) {
                EditorSessionViewportCamera.approach(pose.camera, amount: min(1, deltaTime * 12), in: model)
                camera = EditorSessionViewportCamera.current(model)
                lastFollowedCamera = camera
            }
        }
        let now = ProcessInfo.processInfo.systemUptime
        if let pose = publisher.sample(scene: scene, camera: camera, selected: selected, playing: playing, at: now) {
            host?.publish(pose, at: now)
        }
    }

    private func runHost(project: URL, name: String, server: URL, account: String, token: UUID) async {
        let reader = EditorSessionProjectReader(root: project)
        do {
            guard let snapshot = try await reader.stableSnapshot() else { throw EditorSessionSnapshotError.invalidProject }
            try EditorSessionHostWire.validateManifest(snapshot.project)
            let room = try await EditorSessionRelayClient(server: server).create()
            try Task.checkCancellation()
            skippedFiles = snapshot.skippedFileCount
            host = try EditorSessionHost(
                peer: room.peerID, name: name,
                expiresAt: ProcessInfo.processInfo.systemUptime + min(7_200, room.expiresAt.timeIntervalSinceNow),
                project: snapshot.project
            )
            let transport = CloudWebSocketTransport(credentials: room.relay)
            let events = await transport.eventStream()
            do {
                try await transport.start(configuration: .init(role: .host, sessionID: .init(rawValue: room.sessionID), localPeerID: .init(rawValue: room.peerID)))
                invite = room.joinCode.flatMap(EditorSessionInvite.init(code:))
                let watcher = EditorProjectFileWatcher(root: project, includesPortableMetadata: true) { [weak self] _ in
                    self?.refreshSnapshot(reader, token: token)
                }
                try watcher.start()
                self.watcher = watcher
                refreshSnapshot(reader, token: token)
                try await transportHost(transport, events: events, account: account)
                await transport.stop()
            } catch {
                await transport.stop()
                throw error
            }
        } catch is CancellationError {
            // The editor closed the session before the room became available.
        } catch let error as EditorSessionSnapshotError {
            notice = switch error {
            case .unsupportedProject: .unsupportedProject
            case .limitsExceeded: .projectLimits
            case .invalidProject, .unreadable: .invalidProject
            }
        } catch let error as EditorSessionRelayError {
            notice = .end(error.reason)
        } catch {
            notice = .end(.connectionLost)
        }
        cleanupHost(token)
    }

    private func transportHost(
        _ transport: CloudWebSocketTransport, events: AsyncStream<MultiplayerTransportEvent>, account: String
    ) async throws {
        try await withThrowingTaskGroup(of: Void.self) { tasks in
            tasks.addTask { @Sendable in
                try await self.receiveHostEvents(events)
            }
            tasks.addTask { @Sendable in
                try await self.sendHostFrames(on: transport, account: account)
            }
            defer { tasks.cancelAll() }
            _ = try await tasks.next()
        }
    }

    private func receiveHostEvents(_ events: AsyncStream<MultiplayerTransportEvent>) async throws {
        for await event in events {
            let now = ProcessInfo.processInfo.systemUptime
            switch event {
            case let .received(source, payload): host?.receive(payload, from: source.rawValue, at: now)
            case let .disconnected(peer): host?.disconnected(peer.rawValue, at: now)
            case let .failed(message): throw EditorSessionRelayError(reason: Self.endReason(message))
            case .connected: continue
            }
            refreshPublicState()
        }
    }

    private func sendHostFrames(on transport: CloudWebSocketTransport, account: String) async throws {
        while !Task.isCancelled {
            if EditorCloudAccount.shared.accountID != account { endHosting(reason: .notSignedIn) }
            let now = ProcessInfo.processInfo.systemUptime
            while let item = try host?.next(at: now) {
                try await transport.send(item.frame, to: .peer(.init(rawValue: item.recipient)))
            }
            refreshPublicState()
            if let reason = host?.endReason, host?.hasOutgoing != true {
                if reason != .hostLeft { notice = .end(reason) }
                return
            }
            try await Task.sleep(for: .milliseconds(16))
        }
    }

    private func refreshSnapshot(_ reader: EditorSessionProjectReader, token: UUID) {
        filesTask?.cancel()
        filesTask = Task { [weak self] in
            guard let snapshot = try? await reader.stableSnapshot(),
                  !Task.isCancelled, self?.lease == token else { return }
            self?.host?.offer(snapshot.project)
            self?.skippedFiles = snapshot.skippedFileCount
        }
    }

    private func refreshPublicState() {
        let queued = host?.waiting ?? [:]
        if requests != queued { requests = queued }
        let people = (host?.participants.values ?? [:].values).sorted { $0.id.uuidString < $1.id.uuidString }
        if people != participants { participants = people }
        let transfers = Dictionary(uniqueKeysWithValues: people.compactMap { person in
            host?.transferProgress(for: person.id).map { (person.id, $0) }
        })
        if transfers != transferProgress { transferProgress = transfers }
    }

    private func cleanupHost(_ token: UUID) {
        watcher?.stop()
        watcher = nil
        filesTask?.cancel()
        filesTask = nil
        host = nil
        invite = nil
        hosting = false
        ownerProject = nil
        following = nil
        hostTask = nil
        refreshPublicState()
        release(token)
    }

    static func endReason(_ message: String) -> EditorSessionEndReason {
        switch message {
        case "Session expired": .expired
        case "Session is full": .full
        case "Host disconnected": .hostLeft
        default: .connectionLost
        }
    }
}
