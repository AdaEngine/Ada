#if (os(Windows) || os(Linux)) && arch(x86_64)
import Foundation

/// One supervised Studio helper per loaded module. No package supplies the
/// path, environment or entry point of this executable.
final class EditorNativeConnection: Sendable {
    typealias Wire = EditorNativeProtocol
    typealias Failure = EditorSystemError

    private let child: EditorSystemChild
    private let cleanup: Task<Void, Never>

    static func open(_ job: EditorSystemJob, module: String) async throws -> EditorNativeConnection {
        guard let release = job.access.signed else { throw Failure.unavailable }
        let directory: URL
        do {
            directory = try await release.store.hold(release.item)
        } catch { throw Failure.mismatch }
        let stage = directory.deletingLastPathComponent().appendingPathComponent(UUID().uuidString, isDirectory: true)
        let child: EditorSystemChild
        do {
            try await job.access.check()
            child = try EditorSystemChild.nativeHelper()
        } catch {
            await release.store.relinquish(directory)
            throw error
        }
        let connection = EditorNativeConnection(child, release: release, stage: stage, directory: directory)
        let boot = Wire.Bootstrap(
            root: release.store.root,
            release: release.item.release,
            publisher: release.item.manifest.publisherKey,
            plugin: release.item.id,
            module: module,
            stage: stage
        )
        do {
            let response = try await connection.exchange(.open(boot), timeout: 15)
            guard case .result(.boolean(true)) = response else { throw Failure.mismatch }
            return connection
        } catch {
            child.terminate()
            await connection.cleanup.value
            throw error
        }
    }

    private init(_ child: EditorSystemChild, release: EditorSystemRelease, stage: URL, directory: URL) {
        self.child = child
        let diagnostics = Task.detached {
            // Diagnostics may contain inputs. Drain them without forwarding.
            var remaining = 1_048_576
            while let data = try? await child.read(errorStream: true), !data.isEmpty {
                remaining -= data.count
                if remaining < 0 {
                    child.terminate()
                    return
                }
            }
        }
        cleanup = Task.detached {
            _ = await child.exit.value
            await diagnostics.value
            try? FileManager.default.removeItem(at: stage)
            await release.store.relinquish(directory)
        }
    }

    deinit { child.terminate() }

    func close() async {
        do {
            _ = try await exchange(.shutdown, timeout: 2)
        } catch { child.terminate() }
        await cleanup.value
    }

    func exchange(_ command: Wire.Command, timeout: Int = 5) async throws -> Wire.Reply {
        let request = try Wire.packet(command)
        let child = child
        return try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Wire.Reply.self) { tasks in
                tasks.addTask {
                    do {
                        try await child.send(request)
                        let result = try await Self.receive(child)
                        if case .shutdown = command { _ = await child.exit.value }
                        return result
                    } catch { throw Failure.crash }
                }
                tasks.addTask {
                    try await Task.sleep(for: .seconds(timeout))
                    throw Failure.timeout
                }
                defer { tasks.cancelAll() }
                do {
                    guard let reply = try await tasks.next() else { throw Failure.crash }
                    return reply
                } catch {
                    child.terminate()
                    throw error
                }
            }
        } onCancel: { child.terminate() }
    }

    private static func receive(_ child: EditorSystemChild) async throws -> Wire.Reply {
        var data = Data()
        var size: Int?
        while true {
            let part = try await child.read()
            guard !part.isEmpty, part.count <= Wire.maxFrame + 4 - data.count else { throw Failure.crash }
            data.append(part)
            if data.count >= 4, size == nil { size = try Wire.length(data.prefix(4)) }
            if let size, data.count >= size + 4 {
                guard data.count == size + 4 else { throw Failure.malformed }
                return try JSONDecoder().decode(Wire.Reply.self, from: data.dropFirst(4))
            }
        }
    }
}
#endif
