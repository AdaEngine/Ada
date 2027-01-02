#if os(macOS) || os(Windows) || os(Linux)
import Foundation
import Observation

enum EditorCLIExecutable {
    #if os(Windows)
    private static let name = "adastudio.exe"
    private static let pathSeparator: Character = ";"
    #else
    private static let name = "adastudio"
    private static let pathSeparator: Character = ":"
    #endif

    static func file(at path: String) -> URL? {
        guard isAbsolute(path), !path.utf8.contains(0) else {
            return nil
        }
        let url = URL(fileURLWithPath: path)
        var isDirectory: ObjCBool = false
        let files = FileManager.default
        guard files.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue,
              files.isExecutableFile(atPath: url.path) else {
            return nil
        }
        return url
    }

    static func discover() -> URL? {
        let environmentPath = EditorHostTools.environmentValue("PATH") ?? ""
        #if os(Windows)
        let installedPath = EditorCLIWindowsPath.userPath()
        #else
        let installedPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path
        #endif
        return discover(in: [environmentPath, installedPath])
    }

    static func discover(in searchPaths: [String]) -> URL? {
        for searchPath in searchPaths {
            for entry in searchPath.split(separator: pathSeparator) {
                #if os(Windows)
                let directory = entry.trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                #else
                let directory = String(entry)
                #endif
                guard isAbsolute(directory), !directory.utf8.contains(0) else { continue }
                let candidate = URL(fileURLWithPath: directory, isDirectory: true).appendingPathComponent(name)
                if let executable = file(at: candidate.path) {
                    return executable
                }
            }
        }
        return nil
    }

    private static func isAbsolute(_ path: String) -> Bool {
        #if os(Windows)
        path.hasPrefix("//") || (!path.hasPrefix("/") && EditorHostTools.isAbsolutePath(path))
        #else
        path.hasPrefix("/")
        #endif
    }
}

enum EditorCLIVersionCheck: Equatable, Sendable {
    case version(String)
    case launchFailed(Int32)
    case invalidResponse
    case timedOut

    private struct Report: Decodable {
        let command: String
        let ok: Bool
        let cliVersion: String
    }

    static func run(executable: URL, timeout: Duration = .seconds(10)) async -> Self? {
        let command = EditorProcessCommand(
            executablePath: executable.path,
            arguments: ["--version", "--format", "json"],
            workingDirectory: executable.deletingLastPathComponent(),
            captureLimit: 16_384,
            superviseProcessTree: true
        )
        // A custom wrapper can leave inherited output handles open after its process exits.
        // Return at the deadline independently of the runner's pipe and process cleanup.
        let (results, continuation) = AsyncStream<Self>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let process = Task {
            continuation.yield(await response(execute(command)))
        }
        let deadline = Task {
            do { try await Task.sleep(for: timeout) } catch { return }
            continuation.yield(.timedOut)
        }
        defer {
            continuation.finish()
            process.cancel()
            deadline.cancel()
        }
        var iterator = results.makeAsyncIterator()
        return await iterator.next()
    }

    private static func execute(_ command: EditorProcessCommand) async -> EditorProcessResult {
        #if os(macOS)
        let process: EditorLocalMCPProcess
        do {
            process = try EditorLocalMCPProcess(
                executable: URL(fileURLWithPath: command.executablePath),
                arguments: command.arguments,
                directory: command.workingDirectory,
                environment: EditorHostTools.mergedEnvironment(command.environment)
            )
            try? process.input.close()
        } catch {
            return .init(command: command, exitCode: 127, standardOutput: "", standardError: error.localizedDescription)
        }
        return await withTaskCancellationHandler {
            async let output = read(process.output, limit: command.captureLimit ?? 0)
            async let error = read(process.error, limit: command.captureLimit ?? 0)
            // Reap the child and drain its pipes even when the caller cancels the check.
            let completion = Task {
                var exit = process.exit.makeAsyncIterator()
                return await exit.next() ?? 1
            }
            return await .init(command: command, exitCode: completion.value, standardOutput: output, standardError: error)
        } onCancel: {
            process.terminate()
        }
        #else
        return await EditorProcessRunner().run(command)
        #endif
    }

    #if os(macOS)
    private static func read(_ handle: FileHandle, limit: Int) async -> String {
        var data = Data()
        do {
            for try await chunk in EditorLocalMCPPipe.chunks(handle) {
                data.append(chunk.prefix(max(0, limit - data.count)))
            }
        } catch {
            return ""
        }
        return String(bytes: data, encoding: .utf8) ?? ""
    }
    #endif

    private static func response(_ result: EditorProcessResult) -> Self {
        guard result.succeeded else {
            return .launchFailed(result.exitCode)
        }
        guard let report = try? JSONDecoder().decode(Report.self, from: Data(result.standardOutput.utf8)),
              report.command == "version", report.ok,
              !report.cliVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .invalidResponse
        }
        return .version(report.cliVersion)
    }
}

@MainActor
@Observable
final class EditorCLISetup {
    enum Availability: Equatable, Sendable {
        case found(URL)
        case missing
        case unavailableOverride

        var executable: URL? {
            if case .found(let url) = self {
                return url
            }
            return nil
        }
    }

    static let shared = EditorCLISetup()
    static let notificationID = "studio-cli-setup"
    static let recoveryActions: [EditorNotificationAction] = [
        .init(title: "Install…", destination: .cliInstall),
        .init(title: "Set path…", destination: .cliSettings)
    ]
    private static let preferenceKey = "AdaEditor.CLIExecutablePath"

    private let defaults: UserDefaults
    private let notifications: EditorNotificationCenter
    private let discover: @Sendable () -> URL?
    private var warningOwner: UUID?
    private var offeredSetup = false
    private var revision = 0
    private var publishedRevision = 0
    private(set) var savedPath: String
    private(set) var availability: Availability = .missing

    init(
        defaults: UserDefaults = .standard,
        notifications: EditorNotificationCenter = .shared,
        discover: @escaping @Sendable () -> URL? = { EditorCLIExecutable.discover() }
    ) {
        self.defaults = defaults
        self.notifications = notifications
        self.discover = discover
        self.savedPath = defaults.string(forKey: Self.preferenceKey) ?? ""
    }

    func workbenchDidOpen(owner: UUID) async {
        guard warningOwner == nil else {
            return
        }
        warningOwner = owner
        await refresh()
    }

    func ownsWarning(_ owner: UUID) -> Bool { warningOwner == owner }

    @discardableResult
    func save(_ draft: String) async -> Bool {
        let path = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = await Self.resolve(path: path, discover: discover)
        guard !Task.isCancelled, path.isEmpty || candidate.executable != nil else {
            return false
        }
        revision += 1
        publishedRevision = revision
        if path.isEmpty {
            defaults.removeObject(forKey: Self.preferenceKey)
        } else {
            defaults.set(path, forKey: Self.preferenceKey)
        }
        savedPath = path
        publish(candidate)
        return true
    }

    func refresh() async {
        revision += 1
        let currentRevision = revision
        let path = savedPath
        let candidate = await Self.resolve(path: path, discover: discover)
        guard currentRevision > publishedRevision, path == savedPath, !Task.isCancelled else {
            return
        }
        publishedRevision = currentRevision
        publish(candidate)
    }

    @concurrent
    nonisolated private static func resolve(path: String, discover: @Sendable () -> URL?) async -> Availability {
        if path.isEmpty {
            return discover().map(Availability.found) ?? .missing
        }
        return EditorCLIExecutable.file(at: path).map(Availability.found) ?? .unavailableOverride
    }

    private func publish(_ candidate: Availability) {
        availability = candidate
        if availability.executable != nil {
            notifications.remove(Self.notificationID)
        } else if warningOwner != nil && (!offeredSetup || notifications.notifications.contains { $0.id == Self.notificationID }) {
            offeredSetup = true
            notifications.post(.init(
                id: Self.notificationID,
                source: .studio,
                importance: .warning,
                title: availability == .missing ? "Ada Studio CLI is not installed" : "Configured Ada Studio CLI is unavailable",
                detail: availability == .missing
                    ? "Install the CLI or set the path to its executable."
                    : "The saved path is unavailable. Correct it or clear the field for automatic discovery.",
                actions: Self.recoveryActions,
                requestsSystemDelivery: false
            ))
        }
    }
}
#endif
