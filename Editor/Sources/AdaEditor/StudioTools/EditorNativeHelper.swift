#if (os(Windows) || os(Linux)) && arch(x86_64)
import Foundation

/// Internal entry point of the supervised, single-module child. It has no
/// editor instance, script VM, user document or network service.
enum EditorNativeHelper {
    typealias Wire = EditorNativeProtocol

    static func run() async -> Int32 {
        do {
            guard case .open(let boot) = try receive() else {
                return 2
            }
            let store = EditorStudioExtensionStore(root: boot.root, studioVersion: EditorCLIResources.studioReleaseVersion() ?? "0.0.0")
            let library: EditorNativeLibrary
            do {
                let module = try await store.prepare(boot)
                library = try EditorNativeLibrary(module: module, directory: boot.stage)
            } catch {
                try send(.failure(EditorSystemError.mismatch.rawValue))
                return 3
            }
            return try serve(library)
        } catch { return 1 }
    }

    private static func serve(_ library: EditorNativeLibrary) throws -> Int32 {
        try send(.result(.boolean(true)))
        while true {
            let command = try receive()
            if case .shutdown = command {
                try send(.result(.null))
                return 0
            }
            let reply: Wire.Reply
            do {
                reply = .result(try library.execute(command))
            } catch { reply = .failure(EditorSystemError(error).rawValue) }
            try send(reply)
        }
    }

    private static func receive() throws -> Wire.Command {
        let header = try read(4)
        return try JSONDecoder().decode(Wire.Command.self, from: read(Wire.length(header)))
    }

    private static func send(_ reply: Wire.Reply) throws {
        try FileHandle.standardOutput.write(contentsOf: Wire.packet(reply))
    }

    private static func read(_ length: Int) throws -> Data {
        var bytes = Data()
        while bytes.count < length {
            guard let part = try FileHandle.standardInput.read(upToCount: length - bytes.count), !part.isEmpty else { throw EditorSystemError.closed }
            bytes.append(part)
        }
        return bytes
    }
}
#endif
