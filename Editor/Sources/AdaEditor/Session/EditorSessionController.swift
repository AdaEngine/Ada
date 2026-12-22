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
    private(set) var editLocks: EditorSessionEditLocks?
    private(set) var hostTextDrafts: [String: [String]] = [:]
    private var portableFiles: Set<String> = []
    var notice: Notice?

    @ObservationIgnored private var lease: UUID?
    @ObservationIgnored private var host: EditorSessionHost?
    @ObservationIgnored private weak var hostWorkbench: EditorWorkbenchViewModel?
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
        guard lease == token else {
            return
        }
        lease = nil
    }

    func startHosting(project: URL?, name: String, workbench: EditorWorkbenchViewModel? = nil) {
        guard let project else {
            notice = .saveProject
            return
        }
        guard let account = EditorCloudAccount.shared.accountID else {
            notice = .end(.notSignedIn)
            return
        }
        guard let server = URL(string: EditorCloudAccount.shared.server) else {
            notice = .end(.relayUnavailable)
            return
        }
        guard let token = reserve() else {
            return
        }
        ownerProject = project
        hostWorkbench = workbench
        hosting = true
        notice = nil
        publisher = EditorSessionPresencePublisher()
        hostTask = Task { [weak self] in
            await self?.runHost(project: project, name: name, server: server, account: account, token: token)
        }
    }

    func endHosting(project: URL? = nil, reason: EditorSessionEndReason = .hostLeft) {
        guard hosting, project == nil || ownerProject == project else {
            return
        }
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
        guard host?.endReason == nil, host != nil else {
            return
        }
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
            portableFiles = Set(snapshot.project.files.keys)
            host = try EditorSessionHost(
                peer: room.peerID,
                name: name,
                expiresAt: ProcessInfo.processInfo.systemUptime + min(7_200, room.expiresAt.timeIntervalSinceNow),
                project: snapshot.project,
                editing: hostWorkbench != nil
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
            case let .received(source, payload):
                host?.receive(
                    payload,
                    from: source.rawValue,
                    at: now,
                    readText: readSharedText,
                    commitText: applyTextCommit
                )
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
            self?.portableFiles = Set(snapshot.project.files.keys)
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
        if editLocks != host?.editLocks { editLocks = host?.editLocks }
    }

    private func cleanupHost(_ token: UUID) {
        watcher?.stop()
        watcher = nil
        filesTask?.cancel()
        filesTask = nil
        host = nil
        hostWorkbench = nil
        portableFiles.removeAll()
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

extension EditorSessionController {
    func editHostText(
        _ document: EditorTextDocument, in workbench: EditorWorkbenchViewModel, base: String, changes: [EditorSessionSharedText.Change]
    ) -> Bool {
        if let current = workbench.textDocument(id: document.id),
           EditorSessionSharedText.normalized(current.content).utf8.elementsEqual(base.utf8),
           replaceHostText(current, in: workbench, with: changes) == true {
            return true
        }
        if let path = document.absolutePath, let proposal = EditorSessionSharedText.proposedText(base: base, changes: changes),
           hostTextDrafts[path]?.contains(proposal) != true {
            hostTextDrafts[path, default: []].append(proposal)
        }
        return false
    }

    func dismissHostTextDrafts(path: String) {
        hostTextDrafts[path] = nil
    }

    func replaceHostText(
        _ document: EditorTextDocument, in workbench: EditorWorkbenchViewModel, with changes: [EditorSessionSharedText.Change]
    ) -> Bool? {
        guard hostWorkbench === workbench, host != nil, sharedTextURL(document.relativePath) != nil else {
            return nil
        }
        return host?.editLocalText(
            path: document.relativePath,
            before: document.content,
            changes: changes,
            at: ProcessInfo.processInfo.systemUptime,
            commitText: applyTextCommit
        )
    }

    func sharesHostText(path: String, workbench: EditorWorkbenchViewModel) -> Bool {
        hosting && hostWorkbench === workbench && portableFiles.contains(path) && EditorSessionTextWire.canEdit(path)
    }

    func replaceHostText(_ document: EditorTextDocument, in workbench: EditorWorkbenchViewModel, with text: String) -> Bool? {
        guard sharesHostText(path: document.relativePath, workbench: workbench), host != nil,
              sharedTextURL(document.relativePath) != nil else {
            return nil
        }
        return host?.replaceLocalText(
            path: document.relativePath,
            before: document.content,
            text: text,
            at: ProcessInfo.processInfo.systemUptime,
            commitText: applyTextCommit
        )
    }

    func sharedTextLocked(path: String, workbench: EditorWorkbenchViewModel) -> Bool {
        guard hostWorkbench === workbench, let keys = EditorSessionWriteLeasePaths.keys(for: [path]) else {
            return false
        }
        return editLocks?.leases.contains { lease in
            EditorSessionWriteLeasePaths.overlap(keys, lease.paths.map { $0.lowercased() })
        } == true
    }

    func undoHostText(path: String, workbench: EditorWorkbenchViewModel, undo: Bool) -> Bool? {
        guard hostWorkbench === workbench, host != nil, sharedTextURL(path) != nil else {
            return nil
        }
        return host?.undoLocalText(path: path, undo: undo, at: ProcessInfo.processInfo.systemUptime, commitText: applyTextCommit)
    }

    func sharesAgentText(path: String, project: URL) -> Bool {
        guard let ownerProject, hostWorkbench != nil, host != nil else {
            return false
        }
        let root = ownerProject.resolvingSymlinksInPath().standardizedFileURL
        return root.pathComponents == project.pathComponents && sharedTextURL(path) != nil
    }

    func textForSharedAgent(path: String) -> String? {
        readSharedText(path)
    }

    func applySharedAgentPatch(path: String, oldText: String, newText: String) async throws {
        guard let room = lease else { throw EditorAgentServiceError.providerFailure(L10n.tr("The session ended.")) }
        let request = UUID()
        var generation: Int?
        host?.submitWriteLease(.acquire(request, paths: [path]), at: ProcessInfo.processInfo.systemUptime)
        refreshPublicState()
        defer {
            if lease == room {
                host?.submitWriteLease(.release(request, generation: generation), at: ProcessInfo.processInfo.systemUptime)
                refreshPublicState()
            }
        }
        while lease == room, let result = host?.writeLeaseResult(for: request) {
            try Task.checkCancellation()
            switch result.state {
            case .queued:
                try await Task.sleep(for: .milliseconds(50))
            case .granted:
                generation = result.generation
                guard let generation,
                      let before = readSharedText(path),
                      !oldText.isEmpty, before.components(separatedBy: oldText).count == 2 else {
                    throw EditorAgentServiceError.providerFailure(L10n.tr("Patch must match exactly once"))
                }
                let after = before.replacingOccurrences(of: oldText, with: newText)
                let accepted = host?.replaceLeasedLocalText(
                    path: path,
                    before: before,
                    text: after,
                    request: request,
                    generation: generation,
                    at: ProcessInfo.processInfo.systemUptime,
                    commitText: applyTextCommit
                )
                guard accepted == true else {
                    throw EditorAgentServiceError.providerFailure(L10n.tr("The shared text changed. Review it again."))
                }
                return
            case .released, .rejected:
                throw EditorAgentServiceError.providerFailure(L10n.tr("Could not obtain shared write access"))
            }
        }
        throw EditorAgentServiceError.providerFailure(L10n.tr("The session ended."))
    }

    private func sharedTextURL(_ path: String) -> URL? {
        guard portableFiles.contains(path),
              let root = ownerProject?.resolvingSymlinksInPath().standardizedFileURL,
              EditorSessionWriteLeasePaths.keys(for: [path]) != nil,
              ["ada", "md", "txt"].contains(URL(fileURLWithPath: path).pathExtension.lowercased()) else {
            return nil
        }
        let url = root.appendingPathComponent(path).standardizedFileURL
        guard url.resolvingSymlinksInPath().standardizedFileURL.path == url.path else {
            return nil
        }
        return url
    }

    private func byteLimit(for path: String) -> Int {
        path.hasPrefix("Sources/") ? 512 * 1_024 : EditorSessionAssembler.fileLimit
    }

    private func readSharedText(_ path: String) -> String? {
        guard let url = sharedTextURL(path), let workbench = hostWorkbench else {
            return nil
        }
        if let document = workbench.textDocument(id: "text:" + path) {
            return document.isReadOnly ? nil : document.content
        }
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize, size <= byteLimit(for: path) else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    private func applyTextCommit(_ change: EditorSessionTextCommit) -> Bool {
        guard let url = sharedTextURL(change.path), let workbench = hostWorkbench,
              change.text.utf8.count <= byteLimit(for: change.path),
              let current = readSharedText(change.path), current.utf8.elementsEqual(change.before.utf8) else {
            return false
        }
        let id = "text:" + change.path
        if workbench.textDocument(id: id) == nil {
            workbench.openDocuments.append(.text(EditorTextDocument(
                id: id,
                title: url.lastPathComponent,
                relativePath: change.path,
                absolutePath: url.path,
                language: EditorSourceLanguage.detect(fileName: url.lastPathComponent),
                content: current,
                lastSavedContent: current
            )))
        }
        workbench.updateTextDocument(id: id) { document in
            document.content = change.text
            document.isDirty = true
            document.errorMessage = nil
            document.statusMessage = "Edited"
        }
        return true
    }
}
