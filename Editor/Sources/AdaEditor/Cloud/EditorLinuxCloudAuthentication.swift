#if os(Linux)
import Foundation
import Glibc

/// Desktop integration for the existing Cloud PKCE flow. Only the short-lived
/// callback crosses processes. Session secrets go to Secret Service over stdin.
enum EditorLinuxCloudAuthentication {
    private static let secretTool = "/usr/bin/secret-tool"
    private static let unavailable = EditorCLIError.environment(
        "Ada Cloud requires an unlocked desktop Secret Service and libsecret's secret-tool."
    )

    private static func run(_ tool: String, _ arguments: [String], input: Data? = nil, allowMissing: Bool = false) throws -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let output = Pipe()
        let pipe = Pipe()
        process.standardOutput = output
        let diagnostics = Pipe()
        process.standardError = diagnostics
        process.standardInput = pipe
        guard FileManager.default.isExecutableFile(atPath: tool) else { throw unavailable }
        try process.run()
        let timeout = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: timeout)
        defer { timeout.cancel() }
        if let input { try pipe.fileHandleForWriting.write(contentsOf: input) }
        try pipe.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let errors = diagnostics.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if allowMissing, process.terminationStatus == 1, data.isEmpty, errors.isEmpty {
            return nil
        }
        guard process.terminationStatus == 0 else {
            if tool == secretTool { throw unavailable }
            throw EditorCLIError.environment("Could not register or open the Ada Cloud sign-in link on this desktop.")
        }
        return data
    }

    private static func attributes(_ slot: String) -> [String] {
        ["application", "org.adaengine.cloud", "slot", slot]
    }

    static func read(_ slot: String) throws -> Data? {
        guard let value = try run(secretTool, ["lookup"] + attributes(slot), allowMissing: true) else {
            return nil
        }
        guard let text = String(data: value, encoding: .utf8),
              let data = Data(base64Encoded: text.trimmingCharacters(in: .newlines))
        else { throw unavailable }
        return data
    }

    static func write(_ data: Data, slot: String) throws {
        _ = try run(secretTool, ["store", "--label=Ada Studio Cloud"] + attributes(slot), input: data.base64EncodedData())
    }

    static func remove(_ slot: String) throws {
        _ = try run(secretTool, ["clear"] + attributes(slot), allowMissing: true)
    }

    private static func directory() throws -> URL {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/state/ada-studio/cloud")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let attrs = try FileManager.default.attributesOfItem(atPath: root.path)
        guard attrs[.type] as? FileAttributeType == .typeDirectory,
              attrs[.ownerAccountID] as? UInt32 == getuid(),
              attrs[.posixPermissions] as? Int == 0o700 else {
            throw EditorCLIError.environment("Ada Cloud needs a private callback directory.")
        }
        return root
    }

    @MainActor static func receiveLaunchCallback(_ arguments: [String]) throws -> Bool {
        guard arguments.count == 3, arguments[1] == "--cloud-callback",
              let url = URL(string: arguments[2]), url.scheme == "adaeditor", url.host == "cloud" else { return false }
        guard let state = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "state" })?.value,
              state.utf8.count == 43, state.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else {
            throw EditorCLIError.environment("Invalid Cloud callback.")
        }
        _ = try EditorCloudAccount.exchangeCode(from: url, expectedState: state)
        let root = try directory()
        let pending = root.appendingPathComponent(state + ".pending")
        guard let modified = try? pending.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              Date().timeIntervalSince(modified) < 300 else { return true }
        let staging = root.appendingPathComponent(UUID().uuidString)
        try Data(url.absoluteString.utf8).write(to: staging, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: staging) }
        try FileManager.default.moveItem(at: staging, to: root.appendingPathComponent(state + ".callback"))
        return true
    }

    private static func register() throws {
        let env = ProcessInfo.processInfo.environment
        guard env["DISPLAY"] != nil || env["WAYLAND_DISPLAY"] != nil else {
            throw EditorCLIError.environment("Run auth login from a desktop session with a browser.")
        }
        let mime = "x-scheme-handler/adaeditor"
        let name = "org.adaengine.studio-cloud.desktop"
        let tool = "/usr/bin/xdg-mime"
        let current = try run(tool, ["query", "default", mime]) ?? Data()
        let handler = (String(data: current, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard handler.isEmpty || handler == name else {
            throw EditorCLIError.environment("Another application handles adaeditor links. Check the desktop URL association.")
        }
        let executable = try FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe")
        guard executable.rangeOfCharacter(from: CharacterSet(charactersIn: "\"\n\r%\\$\u{60}")) == nil else {
            throw EditorCLIError.environment("Unsupported desktop executable path.")
        }
        let root = env["XDG_DATA_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/share")
        let folder = root.appendingPathComponent("applications")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let entry = """
        [Desktop Entry]
        Type=Application
        Name=Ada Studio Cloud
        NoDisplay=true
        Exec="\(executable)" --cloud-callback %u
        MimeType=\(mime);
        """
        try Data(entry.utf8).write(to: folder.appendingPathComponent(name), options: .atomic)
        if handler.isEmpty { _ = try run(tool, ["default", name, mime]) }
    }

    @MainActor static func authenticate(url: URL, state: String) async throws -> URL {
        try register()
        let root = try directory()
        let pending = root.appendingPathComponent(state + ".pending")
        let callback = root.appendingPathComponent(state + ".callback")
        try Data().write(to: pending, options: .withoutOverwriting)
        defer {
            try? FileManager.default.removeItem(at: pending)
            try? FileManager.default.removeItem(at: callback)
        }
        let browser = Process()
        browser.executableURL = URL(fileURLWithPath: "/usr/bin/xdg-open")
        browser.arguments = [url.absoluteString]
        browser.standardOutput = FileHandle.nullDevice
        browser.standardError = FileHandle.nullDevice
        try browser.run()
        let deadline = ContinuousClock.now.advanced(by: .seconds(300))
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if let data = try? Data(contentsOf: callback), let text = String(data: data, encoding: .utf8), let result = URL(string: text) {
                _ = try EditorCloudAccount.exchangeCode(from: result, expectedState: state)
                return result
            }
            if !browser.isRunning && browser.terminationStatus != 0 { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw EditorCLIError.environment("Ada Cloud sign-in did not complete. Check the browser and desktop handler.")
    }
}
#endif
