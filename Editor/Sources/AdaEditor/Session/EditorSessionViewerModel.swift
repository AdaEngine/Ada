@_spi(AdaEngine) import AdaEngine
import AdaMultiplayer
import Foundation
import Observation

@MainActor
@Observable
final class EditorSessionViewerModel {
    enum Phase: Equatable {
        case confirm
        case connecting
        case waiting
        case receiving
        case live
        case ended(EditorSessionEndReason)
    }

    var code: String
    var name = ""
    private(set) var phase: Phase = .confirm
    private(set) var document: EditorSceneDocument?
    private(set) var directories: ProjectDirectories?
    private(set) var scenes: [String] = []
    private(set) var files: [String] = []
    private(set) var participants: [EditorSessionParticipant] = []
    private(set) var transfer: (received: Int, total: Int)?
    private(set) var following: UUID?
    private(set) var assetRevision: UInt64 = 0
    private(set) var sharedTextEnabled = false
    private(set) var activeTextPath: String?
    private(set) var sharedText: EditorSessionTextDocumentView?
    private(set) var textLock: EditorSessionEditLock?
    private(set) var interruptedText: String?

    @ObservationIgnored private var guest: EditorSessionGuest?
    @ObservationIgnored private var socketTask: Task<Void, Never>?
    @ObservationIgnored private var snapshot: EditorSessionProject?
    @ObservationIgnored private var workspace: EditorSessionViewerStorage?
    @ObservationIgnored private var publisher = EditorSessionPresencePublisher()
    @ObservationIgnored private var outboundPose: Data?
    @ObservationIgnored private var lastFollowedCamera: EditorSessionCamera?

    init(invite: EditorSessionInvite?) {
        self.code = invite?.formattedCode ?? ""
    }

    var mayJoin: Bool {
        guard socketTask == nil, EditorSessionInvite(code: code) != nil else {
            return false
        }
        return EditorSessionGuest.cleanName(name) != nil
    }

    func join() {
        guard mayJoin, let invite = EditorSessionInvite(code: code), let name = EditorSessionGuest.cleanName(name) else {
            return
        }
        guard let account = EditorCloudAccount.shared.accountID else {
            phase = .ended(.notSignedIn)
            return
        }
        guard let server = URL(string: EditorCloudAccount.shared.server) else {
            phase = .ended(.relayUnavailable)
            return
        }
        guard let token = EditorSessionController.shared.reserve() else {
            return
        }
        phase = .connecting
        publisher = EditorSessionPresencePublisher()
        socketTask = Task { [weak self] in
            defer { EditorSessionController.shared.release(token) }
            await self?.run(invite, name: name, server: server, account: account)
        }
    }

    func leave() {
        guest?.leave()
        socketTask?.cancel()
    }

    func selectScene(_ path: String) {
        guard scenes.contains(path), let project = snapshot, let root = directories?.source,
              let data = project.files[path], let text = String(data: data, encoding: .utf8) else { return }
        let model = EditorSceneFileLoader.model(from: text)
        document = EditorSceneDocument(
            id: "session:" + path,
            title: URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent,
            relativePath: path,
            absolutePath: root.appendingPathComponent(path).path,
            content: text,
            lastSavedContent: nil,
            isReadOnly: true,
            sceneModel: model,
            errorMessage: model == nil ? L10n.tr("The session sent invalid data") : nil,
            isDirty: false,
            statusMessage: nil,
            loadSummary: .init(entityCount: model?.entities.count ?? 0, warnings: [])
        )
    }

    func showScene(_ path: String) {
        activeTextPath = nil
        refreshSharedText()
        selectScene(path)
    }

    func canOpenText(_ path: String) -> Bool {
        sharedTextEnabled && EditorSessionTextWire.canEdit(path)
    }

    func openText(_ path: String) {
        guard files.contains(path), canOpenText(path) else {
            return
        }
        activeTextPath = path
        guest?.openText(path: path)
        refreshSharedText()
    }

    var sharedTextDocument: EditorTextDocument? {
        guard let path = activeTextPath, let root = directories?.source else {
            return nil
        }
        let url = root.appendingPathComponent(path)
        let snapshotText = snapshot?.files[path].flatMap { String(data: $0, encoding: .utf8) }
        return EditorTextDocument(
            id: "session-text:" + path,
            title: url.lastPathComponent,
            relativePath: path,
            absolutePath: url.path,
            language: EditorSourceLanguage.detect(fileName: url.lastPathComponent),
            content: sharedText?.text ?? snapshotText ?? "",
            isReadOnly: !canWriteText,
            statusMessage: sharedText?.hasPending == true ? L10n.tr("Pending") : nil
        )
    }

    var canWriteText: Bool {
        sharedTextEnabled && sharedText?.ready == true && sharedText?.conflict == nil && textLock == nil
    }

    var textLockOwner: String? {
        guard let textLock else {
            return nil
        }
        return participants.first { $0.id == textLock.peer }?.name
    }

    func editText(_ path: String, base: String, replacements: [TextEditorReplacement]) -> Bool {
        guard path == activeTextPath else {
            return false
        }
        let changes = replacements.map {
            EditorSessionSharedText.Change(from: $0.range.lowerBound, to: $0.range.upperBound, insert: $0.text)
        }
        if textLock == nil, sharedText?.text?.utf8.elementsEqual(base.utf8) == true,
           guest?.editText(path: path, changes: changes) == true {
            refreshSharedText()
            return true
        }
        _ = guest?.deferTextEdit(path: path, base: base, changes: changes)
        refreshSharedText()
        return false
    }

    func moveTextHistory(_ path: String, undo: Bool) {
        guard path == activeTextPath, canWriteText else {
            return
        }
        _ = guest?.undoText(path: path, undo: undo)
        refreshSharedText()
    }

    func rememberTextResolution(_ path: String, text: String) {
        guard path == activeTextPath else {
            return
        }
        guest?.rememberTextResolution(path: path, text: text)
    }

    func resolveText(_ path: String, revision: Int, resolution: String?) {
        guard path == activeTextPath else {
            return
        }
        _ = guest?.resolveTextConflict(path: path, revision: revision, resolution: resolution)
        refreshSharedText()
    }

    private func refreshSharedText() {
        let enabled = guest?.canEditSharedText == true
        if sharedTextEnabled != enabled { sharedTextEnabled = enabled }
        let document = activeTextPath.flatMap { guest?.textDocument(path: $0) }
        let lock = activeTextPath.flatMap { guest?.textLock(path: $0) }
        if textLock != lock { textLock = lock }
        if !Self.sameTextView(sharedText, document) { sharedText = document }
    }

    private static func sameTextView(_ current: EditorSessionTextDocumentView?, _ next: EditorSessionTextDocumentView?) -> Bool {
        guard let current, let next else {
            return current == nil && next == nil
        }
        return current.revision == next.revision && current.ready == next.ready && current.unavailable == next.unavailable &&
            current.hasPending == next.hasPending && current.canUndo == next.canUndo && current.canRedo == next.canRedo &&
            current.conflict?.reason == next.conflict?.reason &&
            (current.conflict?.proposed ?? "").utf8.elementsEqual((next.conflict?.proposed ?? "").utf8) &&
            (current.text ?? "").utf8.elementsEqual((next.text ?? "").utf8)
    }

    func follow(_ peer: UUID?) {
        following = following == peer ? nil : peer
        lastFollowedCamera = nil
    }

    func updateView(_ model: EditorSceneViewportModel, scene: String, selected: String?, deltaTime: Float) {
        guard phase == .live else {
            return
        }
        var camera = EditorSessionViewportCamera.current(model)
        if let following {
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
        if let pose = publisher.sample(scene: scene, camera: camera, selected: selected, playing: false, at: now) {
            outboundPose = EditorSessionMessage.presenceData(pose)
        }
    }

    private func run(_ invite: EditorSessionInvite, name: String, server: URL, account: String) async {
        var reason = EditorSessionEndReason.left
        do {
            let room = try await EditorSessionRelayClient(server: server).join(code: invite.code)
            guest = EditorSessionGuest(peerID: room.peerID, name: name, editing: true)
            let socket = CloudWebSocketTransport(credentials: room.relay)
            let events = await socket.eventStream()
            let readiness = await socket.readyPeers()
            do {
                try await socket.start(configuration: .init(role: .peer, sessionID: .init(rawValue: room.sessionID), localPeerID: .init(rawValue: room.peerID)))
                reason = try await receive(socket, events: events, readiness: readiness, expires: room.expiresAt, account: account)
                await socket.stop()
            } catch {
                await socket.stop()
                throw error
            }
        } catch is CancellationError {
            reason = guest?.endReason ?? .left
        } catch let error as EditorSessionRelayError {
            reason = error.reason
        } catch EditorSessionFolderError.diskFull {
            reason = .diskFull
        } catch EditorSessionFolderError.invalidData {
            reason = .invalidData
        } catch {
            reason = .connectionLost
        }
        let pending = guest?.pendingText ?? [:]
        let recovered = pending.count == 1 ? pending.values.first : pending.sorted { $0.key < $1.key }
            .map { $0.key + "\n" + $0.value }.joined(separator: "\n\n")
        if let recovered, !recovered.isEmpty || !pending.isEmpty {
            interruptedText = [interruptedText, recovered].compactMap { $0 }.joined(separator: "\n\n")
        }
        document = nil
        directories = nil
        scenes = []
        files = []
        sharedTextEnabled = false
        activeTextPath = nil
        sharedText = nil
        textLock = nil
        participants = []
        transfer = nil
        snapshot = nil
        outboundPose = nil
        follow(nil)
        if let workspace {
            // Complete cleanup even when the network task has been cancelled by Leave.
            let cleanup = Task { try? await workspace.remove() }
            await cleanup.value
        }
        workspace = nil
        guest = nil
        socketTask = nil
        phase = .ended(reason)
    }

    private func receive(
        _ socket: CloudWebSocketTransport,
        events: AsyncStream<MultiplayerTransportEvent>,
        readiness: AsyncStream<PeerID>,
        expires: Date,
        account: String
    ) async throws -> EditorSessionEndReason {
        try await withThrowingTaskGroup(of: EditorSessionEndReason.self) { tasks in
            tasks.addTask { @Sendable in
                try await self.bindHost(on: socket, readiness: readiness)
            }
            tasks.addTask { @Sendable in
                try await self.receiveEvents(events)
            }
            tasks.addTask { @Sendable in
                try await self.maintain(socket, expires: expires, account: account)
            }
            defer { tasks.cancelAll() }
            return try await tasks.next() ?? .connectionLost
        }
    }

    private func bindHost(on socket: CloudWebSocketTransport, readiness: AsyncStream<PeerID>) async throws -> EditorSessionEndReason {
        for await host in readiness {
            guard guest?.state == .connecting else { continue }
            guest?.connected(host: host.rawValue)
            phase = .waiting
            let outgoing = guest?.outgoing ?? []
            guest?.outgoing.removeAll()
            for frame in outgoing {
                try await socket.send(frame, to: .host)
            }
        }
        return .connectionLost
    }

    private func receiveEvents(_ events: AsyncStream<MultiplayerTransportEvent>) async throws -> EditorSessionEndReason {
        for await event in events {
            switch event {
            case let .received(source, payload): guest?.receive(from: source.rawValue, payload: payload)
            case let .disconnected(peer): guest?.disconnected(peer: peer.rawValue)
            case let .failed(message): return EditorSessionController.endReason(message)
            case .connected: continue
            }
            if let ended = guest?.endReason {
                return ended
            }
            try await refreshGuest()
        }
        return .connectionLost
    }

    private func maintain(_ socket: CloudWebSocketTransport, expires: Date, account: String) async throws -> EditorSessionEndReason {
        while !Task.isCancelled {
            if expires <= Date() {
                return .expired
            }
            if EditorCloudAccount.shared.accountID != account {
                return .notSignedIn
            }
            if let outboundPose {
                self.outboundPose = nil
                try await socket.send(outboundPose, to: .host)
            }
            let outgoing = guest?.outgoing ?? []
            guest?.outgoing.removeAll(keepingCapacity: true)
            for frame in outgoing {
                try await socket.send(frame, to: .host)
            }
            try await Task.sleep(for: .milliseconds(16))
        }
        return .left
    }

    private func refreshGuest() async throws {
        if let guest {
            let people = guest.participants.values.sorted { $0.id.uuidString < $1.id.uuidString }
            if people != participants { participants = people }
            transfer = guest.progress
            if guest.state == .receiving { phase = .receiving }
        }
        refreshSharedText()
        guard let updated = guest?.project, updated != snapshot else {
            return
        }
        let storage: EditorSessionViewerStorage
        if let workspace {
            storage = workspace
        } else {
            storage = try await EditorSessionViewerStorage()
            workspace = storage
        }
        try await storage.write(updated.files, replacing: snapshot?.files ?? [:])
        try Task.checkCancellation()
        let changedAssets = snapshot.map { previous in
            let paths = Set(previous.files.keys).union(updated.files.keys)
            return paths.contains { path in
                path.hasPrefix("Assets/") && path != document?.relativePath && previous.files[path] != updated.files[path]
            }
        } ?? false
        directories = storage.directories
        snapshot = updated
        files = updated.files.keys.sorted()
        if let activeTextPath, !files.contains(activeTextPath) {
            self.activeTextPath = nil
            refreshSharedText()
        }
        scenes = files.filter { $0.lowercased().hasSuffix(".ascn") }
        guard let scene = document?.relativePath, scenes.contains(scene) else {
            guard let start = EditorSessionViewerStorage.entryScene(in: updated.files) ?? scenes.first else {
                throw EditorSessionFolderError.invalidData
            }
            selectScene(start)
            if changedAssets { assetRevision &+= 1 }
            phase = .live
            return
        }
        selectScene(scene)
        if changedAssets { assetRevision &+= 1 }
        phase = .live
    }
}

private actor EditorSessionViewerStorage {
    private let folder: EditorSessionFolder
    nonisolated let directories: ProjectDirectories

    init() async throws {
        let folder = try EditorSessionFolder.create()
        self.folder = folder
        self.directories = ProjectDirectories(
            source: folder.url,
            assetsDirectory: folder.url.appendingPathComponent("Assets", isDirectory: true),
            userDataDirectory: folder.url.appendingPathComponent(".user", isDirectory: true),
            cacheDirectory: folder.url.appendingPathComponent(".cache", isDirectory: true),
            restrictToVirtualRoots: true
        )
    }

    func write(_ files: [String: Data], replacing previous: [String: Data]) throws {
        try folder.write(files, replacing: previous)
    }

    func remove() async throws {
        try await folder.removeWithRetry()
    }

    nonisolated static func entryScene(in files: [String: Data]) -> String? {
        struct Metadata: Decodable {
            struct Runtime: Decodable {
                struct Entry: Decodable { let scene: String? }
                let entry: Entry?
            }
            let runtime: Runtime?
        }
        guard let bytes = files[ProjectSystemPath.metadataFile],
              let scene = (try? JSONDecoder().decode(Metadata.self, from: bytes))?.runtime?.entry?.scene,
              EditorSessionPath.isValid(scene), files[scene] != nil else { return nil }
        return scene
    }
}
