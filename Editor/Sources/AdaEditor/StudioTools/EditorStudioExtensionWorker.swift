#if os(Windows)
import AdaEngine
import Foundation

actor EditorStudioExtensionWorker {
    private struct Request: Encodable {
        let protocolVersion = EditorStudioExtensionManifest.protocolVersion
        let jobID: String
        let prompt: String
        let duration: Double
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
                  event.jobID == job, event.protocolVersion == EditorStudioExtensionManifest.protocolVersion else { return nil }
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
    private let store: EditorStudioExtensionStore
    private let runner: any EditorProcessRunning
    private var running: Set<String> = []

    init(store: EditorStudioExtensionStore, runner: any EditorProcessRunning = EditorProcessRunner()) {
        self.store = store
        self.runner = runner
    }

    func generate(
        item: EditorStudioExtensionStore.InventoryItem,
        prompt: String,
        duration: Double,
        binding: AnimationRigBinding,
        onStatus: @Sendable @escaping (String) async -> Void
    ) async throws -> AnimationLibraryClip {
        let limits = item.manifest.panel.duration ?? .standard
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              prompt.utf8.count <= 4096, !prompt.contains("\0"), duration.isFinite,
              (limits.minimum...limits.maximum).contains(duration) else { throw EditorStudioExtensionError.invalidRequest }
        guard running.insert(item.id).inserted else { throw EditorStudioExtensionError.workerFailed("busy") }
        defer { running.remove(item.id) }
        return try await store.withWorker(for: item) { worker in
            try await self.run(worker: worker, item: item, prompt: prompt, duration: duration, binding: binding, onStatus: onStatus)
        }
    }

    private func run(
        worker: URL,
        item: EditorStudioExtensionStore.InventoryItem,
        prompt: String,
        duration: Double,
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
            jobID: jobID, prompt: prompt, duration: duration, binding: .init(sourceAsset: "", nodes: binding.nodes)
        ))
        guard encoded.count <= 8 * 1024 * 1024 else { throw EditorStudioExtensionError.invalidRequest }
        try encoded.write(to: request, options: .withoutOverwriting)

        let distribution = item.manifest.distribution
        let launch = try await linuxPath(worker, distribution: distribution, directory: directory)
        let input = try await linuxPath(request, distribution: distribution, directory: directory)
        try Task.checkCancellation()
        let command = command(["/usr/bin/timeout", "--kill-after=3s", "30m", "/bin/bash", launch, input], distribution: distribution, directory: directory)
        let progress = Progress()
        let work = Task {
            await runner.run(command) { event in
                guard event.stream == .standardOutput else {
                    return
                }
                for status in await progress.receive(event.text, job: job) { await onStatus(status) }
            }
        }
        let cancellation = directory.appendingPathComponent("cancelled")
        let versionWatch = Task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                if (try? await store.isActive(item)) != true {
                    Self.stop(work, at: cancellation)
                    return
                }
            }
        }
        defer { versionWatch.cancel() }
        let result = await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            Self.stop(work, at: cancellation)
        }
        try Task.checkCancellation()
        guard try await store.isActive(item) else { throw EditorStudioExtensionError.unavailable }
        let last = result.standardOutput.split(whereSeparator: \.isNewline).reversed().lazy.compactMap { Event.decode($0, job: job) }.first
        guard result.succeeded, last?.status == "completed" else { throw EditorStudioExtensionError.workerFailed(last?.status ?? "failed") }
        let data = try EditorStudioExtensionManifest.read(directory.appendingPathComponent("clip.json"), limit: AnimationLibrary.maximumEncodedBytes)
        guard let response = try? JSONDecoder().decode(Response.self, from: data), response.jobID == job,
              response.protocolVersion == EditorStudioExtensionManifest.protocolVersion, !response.clip.tracks.isEmpty else {
            throw EditorStudioExtensionError.invalidResult
        }
        _ = try AnimationLibrary(binding: binding, clips: [response.clip]).encodedData()
        return response.clip
    }

    private static func stop(_ work: Task<EditorProcessResult, Never>, at cancellation: URL) {
        try? Data().write(to: cancellation, options: .withoutOverwriting)
        // The declared worker gets a grace period to stop its WSL child processes.
        Task {
            try? await Task.sleep(for: .seconds(3))
            work.cancel()
        }
    }

    private func linuxPath(_ url: URL, distribution: String, directory: URL) async throws -> String {
        let result = await runner.run(command(["wslpath", "-a", "-u", url.path], distribution: distribution, directory: directory))
        let path = result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.succeeded, path.hasPrefix("/"), !path.contains(where: \.isNewline) else { throw EditorStudioExtensionError.workerUnavailable }
        return path
    }

    private func command(_ arguments: [String], distribution: String, directory: URL) -> EditorProcessCommand {
        let windows = EditorHostTools.environmentValue("SystemRoot") ?? "C:/Windows"
        let wsl = URL(fileURLWithPath: windows).appendingPathComponent("System32/wsl.exe").path
        return .init(
            executablePath: wsl,
            arguments: ["--distribution", distribution, "--exec"] + arguments,
            workingDirectory: directory,
            environment: ["WSLENV": ""],
            displayName: "Studio animation extension",
            captureLimit: 256 * 1024
        )
    }
}
#endif
