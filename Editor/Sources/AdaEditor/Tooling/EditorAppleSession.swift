#if os(macOS)
import Darwin
import Foundation

extension EditorAppleTools {
    func deploy(
        _ target: EditorAppleDestination,
        app: URL,
        bundleID: String,
        arguments: [String],
        running: @Sendable () async -> Void
    ) async throws {
        let device = target.udid
        let live = try await discover(target.platform, devices: !target.simulated)
        guard live.contains(where: { $0.id == target.id && $0.available }) else {
            throw EditorPreviewBuildFailure(message: await L10n.tr("Reconnect the device or choose another destination."))
        }
        let pid: Int32
        if target.simulated {
            _ = try await run(["simctl", "bootstatus", device, "-b"])
            _ = try await run(["simctl", "install", device, app.path])
            _ = try? await run(["open", "-a", "Simulator", "--args", "-CurrentDeviceUDID", device], executable: "/usr/bin/env")
            try Task.checkCancellation()
            let tools = self
            // Finish the launch handshake even if Stop arrives so we can reap precisely this process.
            let reply = try await Task {
                try await tools.run(["simctl", "launch", device, bundleID] + arguments)
            }.value
            guard let value = Int32(reply.split(separator: ":").last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""), value > 0 else {
                throw EditorPreviewBuildFailure(message: reply)
            }
            pid = value
        } else {
            _ = try await run(["devicectl", "device", "install", "app", "--device", device, app.path])
            try Task.checkCancellation()
            let tools = self
            pid = try await Task {
                let launch: Launch = try await tools.deviceResult(["process", "launch", "--device", device, bundleID] + arguments)
                return launch.process.processIdentifier
            }.value
        }
        await running()
        do {
            while try await owns(pid, target: target, bundleID: bundleID) {
                try await Task.sleep(for: .seconds(target.simulated ? 1 : 3))
            }
        } catch {
            if Task.isCancelled {
                let tools = self
                try await Task {
                    guard try await tools.owns(pid, target: target, bundleID: bundleID) else {
                        return
                    }
                    if target.simulated {
                        _ = try await tools.run(["simctl", "terminate", device, bundleID])
                    } else {
                        _ = try await tools.run(["devicectl", "device", "process", "terminate", "--device", device, "--pid", String(pid)])
                    }
                }.value
                throw CancellationError()
            }
            throw error
        }
    }

    private struct Response<Value: Decodable>: Decodable { let result: Value }
    private struct Launch: Decodable {
        struct ProcessInfo: Decodable { let processIdentifier: Int32 }
        let process: ProcessInfo
    }
    private struct Listing: Decodable {
        struct DeviceProcess: Decodable { let processIdentifier: Int32; let executable: String? }
        let runningProcesses: [DeviceProcess]
    }

    private func deviceResult<Value: Decodable>(_ args: [String]) async throws -> Value {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        _ = try await run(["devicectl", "device"] + Array(args.prefix(2)) + ["--json-output", file.path] + Array(args.dropFirst(2)))
        return try JSONDecoder().decode(Response<Value>.self, from: Data(contentsOf: file)).result
    }

    private func owns(_ pid: Int32, target: EditorAppleDestination, bundleID: String) async throws -> Bool {
        if target.simulated {
            guard kill(pid, 0) == 0 else {
                return false
            }
            let listing = try await run(["simctl", "spawn", target.udid, "launchctl", "list"])
            return listing.split(separator: "\n").contains {
                $0.split(whereSeparator: \.isWhitespace).first == Substring(String(pid)) && $0.contains(bundleID)
            }
        }
        let listing: Listing = try await deviceResult(["info", "processes", "--device", target.udid])
        return listing.runningProcesses.contains { $0.processIdentifier == pid && $0.executable?.hasSuffix("/StudioGame") == true }
    }
}
#endif
