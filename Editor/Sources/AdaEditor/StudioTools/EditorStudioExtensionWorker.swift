#if os(Windows) || os(Linux)
import AdaEngine
import AdaUIDescription
import Foundation

actor EditorStudioExtensionWorker {
    private struct Request: Encodable {
        let protocolVersion = EditorStudioExtensionManifest.jobProtocolVersion
        let jobID: String
        let parameters: UIValue
        let binding: AnimationRigBinding
    }

    private struct Response: Decodable {
        let protocolVersion: Int
        let jobID: UUID
        let clip: AnimationLibraryClip
    }

    private struct Event: Decodable, Sendable {
        let protocolVersion: Int
        let jobID: UUID
        let status: String

        static func decode(_ line: Substring, job: UUID) -> Self? {
            guard line.utf8.count <= 1024, let event = try? JSONDecoder().decode(Self.self, from: Data(line.utf8)),
                  event.jobID == job, event.protocolVersion == EditorStudioExtensionManifest.jobProtocolVersion else { return nil }
            return event
        }
    }

    private actor Progress {
        private var pending = ""

        func receive(_ chunk: String, job: UUID) -> [String] {
            pending += chunk
            var statuses: [String] = []
            while let boundary = pending.firstIndex(where: \.isNewline) {
                if let event = Event.decode(pending[..<boundary], job: job) { statuses.append(event.status) }
                pending.removeSubrange(...boundary)
            }
            if pending.utf8.count > 1024 { pending = "" }
            return statuses
        }
    }

    static let shared = EditorStudioExtensionWorker(store: .shared)
    private static let jobDeadline: Duration = .seconds(7200)
    private let store: EditorStudioExtensionStore
    private let runner: any EditorProcessRunning
    private var running: Set<String> = []

    init(store: EditorStudioExtensionStore, runner: any EditorProcessRunning = EditorProcessRunner()) {
        self.store = store
        self.runner = runner
    }

    func generate(
        item: EditorStudioExtensionStore.InventoryItem,
        parameters: UIValue,
        binding: AnimationRigBinding,
        onStatus: @Sendable @escaping (String) async -> Void
    ) async throws -> AnimationLibraryClip {
        guard item.manifest.capability == "animation.generate", item.manifest.system == nil, case .object = parameters, try JSONEncoder().encode(parameters).count <= 65_536 else {
            throw EditorStudioExtensionError.invalidRequest
        }
        guard running.insert(item.id).inserted else { throw EditorStudioExtensionError.workerFailed("busy") }
        defer { running.remove(item.id) }
        return try await store.withWorker(for: item) { worker in
            try await self.run(worker: worker, item: item, parameters: parameters, binding: binding, onStatus: onStatus)
        }
    }

    private func run(
        worker: URL,
        item: EditorStudioExtensionStore.InventoryItem,
        parameters: UIValue,
        binding: AnimationRigBinding,
        onStatus: @Sendable @escaping (String) async -> Void
    ) async throws -> AnimationLibraryClip {
        try Task.checkCancellation()

        let job = UUID()
        let jobID = job.uuidString.lowercased()
        let directory = store.root.appendingPathComponent("Jobs/" + jobID, isDirectory: true)
        let files = FileManager.default
        guard EditorAnimationAuthoringService.canonicalDestination(directory).path == directory.standardizedFileURL.path else {
            throw EditorStudioExtensionError.invalidPackage
        }
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: directory) }
        let request = directory.appendingPathComponent("request.json")
        let encoded = try JSONEncoder().encode(Request(
            jobID: jobID, parameters: parameters, binding: .init(sourceAsset: "", nodes: binding.nodes)
        ))
        guard encoded.count <= 8 * 1024 * 1024 else { throw EditorStudioExtensionError.invalidRequest }
        try encoded.write(to: request, options: .withoutOverwriting)

        try Task.checkCancellation()
        let command = EditorProcessCommand(
            executablePath: worker.path,
            arguments: [request.path],
            workingDirectory: worker.deletingLastPathComponent(),
            displayName: "Studio animation extension",
            captureLimit: 256 * 1024,
            superviseProcessTree: true
        )
        let progress = Progress()
        let work = Task {
            await runner.run(command) { event in
                guard event.stream == .standardOutput else {
                    return
                }
                for status in await progress.receive(event.text, job: job) { await onStatus(status) }
            }
        }
        let deadline = Task {
            do { try await Task.sleep(for: Self.jobDeadline) } catch { return false }
            work.cancel()
            return true
        }
        let versionWatch = Task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                if (try? await store.isActive(item)) != true {
                    work.cancel()
                    return
                }
            }
        }
        defer { versionWatch.cancel() }
        let result = await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
        }
        deadline.cancel()
        try Task.checkCancellation()
        guard try await store.isActive(item) else { throw EditorStudioExtensionError.unavailable }
        if await deadline.value { throw EditorStudioExtensionError.workerFailed("timedOut") }
        if result.exitCode == 127 { throw EditorStudioExtensionError.workerUnavailable }
        let last = result.standardOutput.split(whereSeparator: \.isNewline).reversed().lazy.compactMap { Event.decode($0, job: job) }.first
        guard result.succeeded, last?.status == "completed" else { throw EditorStudioExtensionError.workerFailed(last?.status ?? "failed") }
        let data = try EditorStudioExtensionManifest.read(directory.appendingPathComponent("clip.json"), limit: AnimationLibrary.maximumEncodedBytes)
        guard let response = try? JSONDecoder().decode(Response.self, from: data), response.jobID == job,
              response.protocolVersion == EditorStudioExtensionManifest.jobProtocolVersion, !response.clip.tracks.isEmpty else {
            throw EditorStudioExtensionError.invalidResult
        }
        _ = try AnimationLibrary(binding: binding, clips: [response.clip]).encodedData()
        return response.clip
    }
}
#endif
