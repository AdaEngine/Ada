import AdaScripting
import Foundation

struct EditorSystemRelease: Sendable {
    let store: EditorStudioExtensionStore
    let item: EditorStudioExtensionStore.InventoryItem
}

#if canImport(CStudioSystem)
/// Child identifiers are tickets in this session, never operating-system PIDs.
actor EditorSystemProcess {
    typealias Value = AdaScriptSystemValue
    typealias Failure = EditorSystemError

    private struct Active {
        let child: EditorSystemChild
        var remaining: Int
        var inputClosed = false
        var stopped = false
        var timedOut = false
    }

    private var children: [UUID: Active] = [:]
    private var reservations = 0

    func execute(_ job: EditorSystemJob) async throws -> Value {
        if let target = job.arguments.first?.ticket {
            return try await control(job, childID: target)
        }
        let args = job.arguments[1].array?.compactMap(\.string) ?? []
        let stdin = job.arguments.count == 3 ? job.arguments[2].data : nil
        guard let program = job.access.manifest.programs?.first(where: { $0.id == job.arguments.first?.string }),
              program.permits(args), (stdin?.count ?? 0) <= (program.maximumInputBytes ?? 0) else { throw Failure.denied }
        guard reservations < 4 else { throw Failure.limit }
        reservations += 1
        defer { reservations -= 1 }
        if let file = program.file {
            guard let release = job.access.signed, let digest = release.item.manifest.files[file] else { throw Failure.denied }
            return try await release.store.withWorker(for: release.item) { url in
                let executable = url.deletingLastPathComponent().appendingPathComponent(file)
                return try await self.launch(job, program: program, url: executable, digest: digest, args: args, stdin: stdin)
            }
        }
        guard let selected = job.access.grant.selections[program.id], let url = try? selected.resolve() else { throw Failure.changed }
        #if os(macOS)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #endif
        return try await launch(job, program: program, url: url, digest: selected.identity, args: args, stdin: stdin)
    }

    private func control(_ job: EditorSystemJob, childID: UUID) async throws -> Value {
        guard var entry = children[childID], !entry.stopped, !entry.timedOut else { throw Failure.expired }
        switch job.operation {
        case "process.running": return .bool(true)
        case "process.stop":
            entry.stopped = true
            children[childID] = entry
            entry.child.terminate()
            return .bool(true)
        case "process.closeInput":
            guard !entry.inputClosed else { throw Failure.closed }
            entry.inputClosed = true
            children[childID] = entry
            try await entry.child.send(nil)
            return .bool(true)
        case "process.write":
            guard !entry.inputClosed, let data = job.arguments[1].data else { throw Failure.closed }
            guard data.count <= entry.remaining else { throw Failure.limit }
            entry.remaining -= data.count
            children[childID] = entry
            try await entry.child.send(data)
            return .integer(Int64(data.count))
        default: throw Failure.denied
        }
    }

    private func timeout(_ id: UUID) {
        guard let child = children[id]?.child else {
            return
        }
        children[id]?.timedOut = true
        child.terminate()
    }

    private func launch(
        _ job: EditorSystemJob, program: EditorSystemManifest.Program, url: URL, digest: String, args: [String], stdin: Data?
    ) async throws -> Value {
        try await job.access.check()
        let child = try EditorSystemChild(executable: url, digest: digest, arguments: args, directory: url.deletingLastPathComponent())
        let stream = job.operation == "process.spawn"
        let id = job.id
        children[id] = Active(child: child, remaining: program.maximumInputBytes ?? 0, inputClosed: !stream)
        let timer = Task {
            try await Task.sleep(for: .seconds(program.timeoutSeconds ?? 60))
            timeout(id)
        }
        defer {
            timer.cancel()
            children[id] = nil
            child.terminate()
        }
        return try await withTaskCancellationHandler {
            do {
                if stream { try await job.emit(.ready) }
                async let output = Self.drain(child, stderr: false, stream: stream ? job : nil)
                async let error = Self.drain(child, stderr: true, stream: stream ? job : nil)
                if !stream {
                    do {
                        if let stdin { try await child.send(stdin) }
                        try await child.send(nil)
                    } catch {
                        child.terminate()
                        throw error
                    }
                }
                let (stdout, stderr) = try await (output, error)
                let exit = await child.exit.value
                try Task.checkCancellation()
                guard children[id]?.timedOut != true else { throw Failure.timeout }
                guard children[id]?.stopped != true else { throw CancellationError() }
                var payload: [String: Value] = ["exitCode": .integer(Int64(exit))]
                if !stream {
                    payload["stdout"] = .bytes(stdout)
                    payload["stderr"] = .bytes(stderr)
                }
                return .object(payload)
            } catch {
                child.terminate()
                _ = await child.exit.value
                if children[id]?.timedOut == true { throw Failure.timeout }
                if children[id]?.stopped == true { throw CancellationError() }
                throw error
            }
        } onCancel: { child.terminate() }
    }

    private static func drain(_ child: EditorSystemChild, stderr: Bool, stream: EditorSystemJob?) async throws -> Data {
        var result = Data()
        var remaining = (stream == nil ? 2 : 64) * 1_024 * 1_024
        do {
            while true {
                try Task.checkCancellation()
                let bytes = try await child.read(errorStream: stderr)
                if bytes.isEmpty {
                    return result
                }
                guard bytes.count <= remaining else { throw Failure.limit }
                remaining -= bytes.count
                if let stream {
                    try await stream.emit(.data, .object(["channel": .string(stderr ? "stderr" : "stdout"), "data": .bytes(bytes)]))
                } else {
                    result.append(bytes)
                }
            }
        } catch {
            child.terminate()
            throw error
        }
    }
}
#endif
