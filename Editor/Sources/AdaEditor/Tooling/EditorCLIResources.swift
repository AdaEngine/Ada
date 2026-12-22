#if os(macOS) || os(Windows) || os(Linux)
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum EditorCLIResources {
    static func documentation(_ invocation: EditorCLIInvocation, report: inout EditorCLIReport) async throws {
        let operands = invocation.operands
        if operands.first == "cache" {
            guard invocation.options["version"] == nil else { throw EditorCLIError.argument("Use a positional version with 'docs cache'.") }
            try await documentationCache(Array(operands.dropFirst()), report: &report)
            return
        }
        let articles: [EditorDocumentationArticle]
        if let version = invocation.options["version"] {
            let file = try docsCacheFile(version)
            articles = try JSONDecoder().decode([EditorDocumentationArticle].self, from: Data(contentsOf: file))
        } else {
            articles = try EditorDocumentationLibrary.load()
        }
        switch operands.first {
        case nil, "toc":
            guard operands.count <= 1 else { throw EditorCLIError.argument("Use 'docs toc'.") }
            report.entries = articles.map(indexEntry(for:))
        case "search":
            guard operands.count > 1 else { throw EditorCLIError.argument("Use 'docs search <query>'.") }
            let terms = operands.dropFirst().joined(separator: " ").split(whereSeparator: \.isWhitespace)
            report.entries = articles.filter { article in
                let text = article.section + " " + article.plainText
                return terms.allSatisfy { text.localizedStandardContains(String($0)) }
            }.map(indexEntry(for:))
        case let id?:
            guard operands.count == 1 else { throw EditorCLIError.argument("Use 'docs <article-id>'.") }
            guard let article = articles.first(where: { $0.id == id }) else {
                throw EditorCLIError.argument("Unknown article '\(id)'. Use 'docs toc' to list article IDs.")
            }
            report.details = indexEntry(for: article)
            report.details["content"] = article.plainText
        }
    }

    private static let docsCacheRoot = EditorProjectStore.defaultStorageURL().deletingLastPathComponent()
        .appendingPathComponent("DocumentationCache", isDirectory: true)

    private static func docsCacheFile(_ version: String) throws -> URL {
        guard version.range(of: #"^[A-Za-z0-9][A-Za-z0-9._+-]{0,79}$"#, options: .regularExpression) != nil else {
            throw EditorCLIError.argument("Specify a valid Ada Studio release tag.")
        }
        let url = docsCacheRoot.appendingPathComponent(version + ".json")
        guard url.resolvingSymlinksInPath().standardizedFileURL.path == url.standardizedFileURL.path else {
            throw EditorCLIError.environment("The documentation cache resolves through a symbolic link.")
        }
        return url
    }

    private static func documentationCache(_ operands: [String], report: inout EditorCLIReport) async throws {
        let manager = FileManager.default
        switch operands.first {
        case nil, "list":
            guard operands.count <= 1 else { throw EditorCLIError.argument("Use 'docs cache' to list cached versions.") }
            let files = (try? manager.contentsOfDirectory(at: docsCacheRoot, includingPropertiesForKeys: nil)) ?? []
            report.entries = files.filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }
                .map { ["version": $0.deletingPathExtension().lastPathComponent] }
        case "add":
            guard operands.count == 2 else { throw EditorCLIError.argument("Use 'docs cache add <release-tag>'.") }
            let version = operands[1]
            let file = try docsCacheFile(version)
            guard let url = URL(string: "https://github.com/AdaEngine/Ada/releases/download/\(version)/ada-studio-docs.json") else {
                throw EditorCLIError.argument("Invalid release tag.")
            }
            let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 30))
            guard let response = response as? HTTPURLResponse, response.statusCode == 200,
                  data.count <= 16 * 1024 * 1024,
                  let articles = try? JSONDecoder().decode([EditorDocumentationArticle].self, from: data), !articles.isEmpty else {
                throw EditorCLIError.environment("No supported documentation catalog is published for \(version).")
            }
            try manager.createDirectory(at: docsCacheRoot, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            report.details = ["version": version, "articles": String(articles.count)]
        case "clear":
            guard operands.count <= 2 else { throw EditorCLIError.argument("Use 'docs cache clear [release-tag]'.") }
            let versions: [String]
            if operands.count == 2 {
                versions = [operands[1]]
            } else {
                let files = (try? manager.contentsOfDirectory(at: docsCacheRoot, includingPropertiesForKeys: nil)) ?? []
                versions = files.filter { $0.pathExtension == "json" }.map { $0.deletingPathExtension().lastPathComponent }
            }
            for version in versions {
                let file = try docsCacheFile(version)
                if manager.fileExists(atPath: file.path) { try manager.removeItem(at: file) }
            }
        default:
            throw EditorCLIError.argument("Use 'docs cache [add|clear]'.")
        }
    }

    static func skills(_ operands: [String], report: inout EditorCLIReport) throws {
        let skills = EditorAgentSkillStore.bundledSkills()
        switch operands {
        case [], ["list"]:
            report.entries = skills.map { ["id": $0.id, "name": $0.name, "description": $0.description ?? ""] }
        default:
            guard operands.count == 2, operands[0] == "show", let skill = skills.first(where: { $0.id == operands[1] }) else {
                throw EditorCLIError.argument("Use 'skill list' or 'skill show <id>' with an installed Studio skill ID.")
            }
            report.details = ["id": skill.id, "content": skill.instructions]
        }
    }

    static func projects(
        _ invocation: EditorCLIInvocation,
        store: EditorProjectStore = .init(),
        runner: any EditorProcessRunning,
        log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void,
        report: inout EditorCLIReport
    ) async throws {
        let root = invocation.projectURL
        let operands = invocation.operands
        let operation = operands.first ?? "list"
        report.command = "projects " + operation
        guard invocation.options["lint"] == nil, invocation.options["template"] == nil || operation == "create" else {
            throw EditorCLIError.argument("--lint requires 'projects verify'; --template requires 'projects create'.")
        }
        guard invocation.options["url"] == nil || operation == "link", invocation.options["output"] == nil || operation == "export",
              invocation.options["apply"] == nil || operation == "clean" else {
            throw EditorCLIError.argument("--url requires 'projects link'; --apply requires 'projects clean'.")
        }
        guard operands.count <= (operation == "link" ? 3 : ["create", "clone", "unlink", "import"].contains(operation) ? 2 : 1) else {
            throw EditorCLIError.argument("Select a project directory with --project.")
        }
        switch operation {
        case "list":
            report.entries = try store.loadProjects().map(projectEntry(for:))
        case "report":
            report.entries = try store.loadProjects().map { reference in
                let available = (try? ProjectSystem.validateProjectLayout(at: store.resolveProjectURL(for: reference))) != nil
                return projectEntry(for: reference).merging(["available": String(available)]) { _, new in new }
            }
        case "pin", "unpin":
            report.details = projectEntry(for: try store.setPinned(operation == "pin", for: root))
        case "export":
            guard let output = invocation.options["output"] else { throw EditorCLIError.argument("Use 'projects export --output <ZIP>'.") }
            let archive = URL(fileURLWithPath: output).standardizedFileURL
            try EditorCLIAssetBundle.exportProject(at: root, to: archive)
            report.artifacts = [archive.path]
        case "import":
            guard operands.count == 2, invocation.options["project"] != nil else {
                throw EditorCLIError.argument("Use 'projects import <ZIP> --project <new-directory>'.")
            }
            let archive = URL(fileURLWithPath: operands[1]).standardizedFileURL
            try EditorCLIAssetBundle.importProject(archive, to: root)
            report.details = projectEntry(for: try store.rememberProject(at: root))
        case "add":
            let project = try ProjectSystem.validateProjectLayout(at: root)
            let reference = try store.rememberProject(at: root, name: project.project.displayName ?? project.project.name)
            report.details = projectEntry(for: reference)
        case "remove":
            let path = root.resolvingSymlinksInPath().standardizedFileURL.path
            guard let reference = try store.loadProjects().first(where: {
                store.resolveProjectURL(for: $0).resolvingSymlinksInPath().standardizedFileURL.path == path
            }) else {
                throw EditorCLIError.project("The project directory is not registered.")
            }
            try store.removeRecentProject(reference)
            report.details = projectEntry(for: reference)
        case "create":
            guard operands.count == 2 else { throw EditorCLIError.argument("Use 'projects create <name> --project <parent-directory>'.") }
            let name = invocation.options["template"] ?? EditorProjectTemplate.adaScript.rawValue
            guard let template = EditorProjectTemplate(rawValue: name) else {
                throw EditorCLIError.argument("Unknown project template. Choose adaScript or adaScriptWithSwift.")
            }
            let reference = try store.createProject(named: operands[1], at: root, template: template)
            report.details = projectEntry(for: reference)
        case "open":
            _ = try store.projectForOpening(at: root)
            try EditorCommandLineProject.open(root)
            report.details["path"] = root.path
        case "close":
            report.result = try await EditorCLIWorkspace.closeProject(at: root)
        case "size":
            _ = try ProjectSystem.validateProjectLayout(at: root)
            let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey]
            guard let files = store.fileManager.enumerator(at: root, includingPropertiesForKeys: keys) else {
                throw EditorCLIError.project("Could not read the project directory.")
            }
            var bytes = 0
            while let item = files.nextObject() {
                guard let file = item as? URL else {
                    continue
                }
                let values = try file.resourceValues(forKeys: Set(keys))
                if values.isSymbolicLink == true {
                    files.skipDescendants()
                } else if values.isRegularFile == true {
                    bytes += values.fileSize ?? 0
                }
            }
            report.details["bytes"] = String(bytes)
        case "require":
            let project = try ProjectSystem.validateProjectLayout(at: root)
            if let minimum = project.engine.minimumVersion {
                guard let installed = studioReleaseVersion(),
                      let minimumParts = releaseVersionParts(minimum), let installedParts = releaseVersionParts(installed) else {
                    throw EditorCLIError.environment("The installed Studio release or the project's minimum version could not be determined.")
                }
                report.details["minimumVersion"] = minimum
                report.details["installedVersion"] = installed
                guard !installedParts.lexicographicallyPrecedes(minimumParts) else {
                    throw EditorCLIError.environment("This project requires Ada Studio \(minimum). Install a compatible release.")
                }
            } else {
                report.details["requirement"] = "none"
            }
        case "upgrade":
            let project = try ProjectSystem.validateProjectLayout(at: root)
            try ProjectSystem.saveProject(project, at: root)
            report.project = project
        case "clean":
            try cleanProject(root, apply: invocation.options["apply"] == "true", report: &report)
        case "exec":
            _ = try ProjectSystem.validateProjectLayout(at: root)
            guard let executable = invocation.childArguments.first else {
                throw EditorCLIError.argument("Use 'projects exec --project <directory> -- <executable> [args]'.")
            }
            let path = EditorHostTools.isAbsolutePath(executable) ? executable : EditorHostTools.executable(executable)
            let command = EditorProcessCommand(executablePath: path, arguments: Array(invocation.childArguments.dropFirst()), workingDirectory: root)
            let result = await runner.run(command, output: log)
            try Task.checkCancellation()
            report.details["childExitCode"] = String(result.exitCode)
            report.exitCode = result.exitCode
            report.ok = result.succeeded
        case "clone":
            guard operands.count == 2, invocation.options["project"] != nil, !store.fileManager.fileExists(atPath: root.path) else {
                throw EditorCLIError.argument("Use 'projects clone <url> --project <new-directory>'.")
            }
            let parent = root.deletingLastPathComponent()
            let stage = parent.appendingPathComponent(".ada-clone-" + UUID().uuidString)
            defer { try? store.fileManager.removeItem(at: stage) }
            _ = try await git(["clone", "--", operands[1], stage.path], at: parent, runner: runner, log: log)
            _ = try ProjectSystem.validateProjectLayout(at: stage)
            try store.fileManager.moveItem(at: stage, to: root)
            report.details = projectEntry(for: try store.rememberProject(at: root))
        case "link", "unlink":
            if operands.dropFirst().first == "cloud" {
                let mode = operation == "link"
                guard operands.count == (mode ? 3 : 2), invocation.options["url"] == nil else {
                    throw EditorCLIError.argument("Use 'projects link cloud <page-id>' or 'projects unlink cloud'.")
                }
                report.details = try await EditorCLICloudCommands.linkProject(at: root, page: mode ? operands.last : nil)
                return
            }
            guard operands == [operation, "vcs"] else {
                throw EditorCLIError.argument("Use 'projects link vcs --url <origin>' or 'projects unlink vcs'.")
            }
            try await changeOrigin(in: root, operation: operation, url: invocation.options["url"], runner: runner, log: log)
        default:
            throw EditorCLIError.argument("Unknown projects command '\(operation)'. Run 'adastudio --help'.")
        }
    }

    static func studioReleaseVersion() -> String? {
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            return version
        }
        guard let executable = Bundle.main.executableURL else {
            return nil
        }
        let receipt = executable.deletingLastPathComponent().appendingPathComponent("release.json")
        guard let handle = try? FileHandle(forReadingFrom: receipt) else {
            return nil
        }
        defer { try? handle.close() }
        guard let bytes = try? handle.read(upToCount: 8193), bytes.count <= 8192,
              let value = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { return nil }
        return value["version"] as? String
    }

    private static func releaseVersionParts(_ version: String) -> [Int]? {
        let pattern = #"^(?:editor-)?v?([0-9]+\.[0-9]+(?:\.[0-9]+)?)(?:-[0-9]{8})?$"#
        guard version.range(of: pattern, options: .regularExpression) != nil,
              let numeric = version.range(of: #"[0-9]+\.[0-9]+(?:\.[0-9]+)?"#, options: .regularExpression) else { return nil }
        let fields = version[numeric].split(separator: ".")
        let components = fields.compactMap { Int($0) }
        guard components.count == fields.count, components.count == 2 || components.count == 3 else {
            return nil
        }
        return components.count == 2 ? components + [0] : components
    }

    private static func cleanProject(_ root: URL, apply: Bool, report: inout EditorCLIReport) throws {
        _ = try ProjectSystem.validateProjectLayout(at: root)
        let canonical = root.resolvingSymlinksInPath().standardizedFileURL
        let manager = FileManager.default
        let directories = [".ada/cli-build", ".ada/android-build"].map { canonical.appendingPathComponent($0).standardizedFileURL }
        for directory in directories {
            guard EditorCLIWorkspace.canonical(directory) == directory.path else {
                throw EditorCLIError.project("A generated directory resolves through a symbolic link.")
            }
        }
        if apply {
            let lock = try EditorCLIBuildLock(at: canonical.appendingPathComponent(".ada/cli-build.lock"), purpose: "project cleanup")
            defer { lock.release() }
            for directory in directories where manager.fileExists(atPath: directory.path) { try manager.removeItem(at: directory) }
        }
        report.entries = directories.map { ["path": $0.path] }
        report.details["applied"] = String(apply)
    }

    private static func changeOrigin(
        in root: URL,
        operation: String,
        url: String?,
        runner: any EditorProcessRunning,
        log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void
    ) async throws {
        _ = try ProjectSystem.validateProjectLayout(at: root)
        let repository = try await git(["rev-parse", "--show-toplevel"], at: root, runner: runner, log: log)
        let path = URL(fileURLWithPath: repository.trimmingCharacters(in: .whitespacesAndNewlines))
        guard EditorCLIWorkspace.canonical(path) == EditorCLIWorkspace.canonical(root) else {
            throw EditorCLIError.project("The project must be the root of its Git repository.")
        }
        let remotes = try await git(["remote"], at: root, runner: runner, log: log)
        let hasOrigin = remotes.split(whereSeparator: \.isNewline).contains("origin")
        if operation == "link" {
            guard let url else { throw EditorCLIError.argument("Use 'projects link vcs --url <origin>'.") }
            guard !hasOrigin else { throw EditorCLIError.project("The repository already has an origin remote.") }
            _ = try await git(["remote", "add", "--", "origin", url], at: root, runner: runner, log: log)
        } else if hasOrigin {
            _ = try await git(["remote", "remove", "origin"], at: root, runner: runner, log: log)
        }
    }

    private static func git(
        _ arguments: [String],
        at root: URL,
        runner: any EditorProcessRunning,
        log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void
    ) async throws -> String {
        let command = EditorProcessCommand(
            executablePath: EditorHostTools.executable("git"),
            arguments: arguments,
            workingDirectory: root,
            environment: ["GIT_ALLOW_PROTOCOL": "file:https:ssh"]
        )
        let result = await runner.run(command, output: log)
        try Task.checkCancellation()
        guard result.succeeded else { throw EditorCLIError.environment("Git could not complete the project operation.") }
        return result.standardOutput
    }

    @MainActor
    static func plugins(_ invocation: EditorCLIInvocation, report: inout EditorCLIReport) async throws {
        let project = invocation.projectURL
        _ = try ProjectSystem.validateProjectLayout(at: project)
        let arguments = invocation.operands
        let version = invocation.options["version"]
        if version != nil, !["install", "upgrade"].contains(arguments.first ?? "") {
            throw EditorCLIError.argument("--version applies to Store plugin installation or upgrade.")
        }
        switch arguments.first {
        case nil, "list":
            guard arguments.count <= 1 else { throw EditorCLIError.argument("Use 'plugin list'.") }
            report.entries = try EditorStudioToolDiscovery.discover(at: project).map { definition in
                ["id": definition.schema.id, "version": definition.schema.version, "path": definition.directory.path]
            }
        case "install", "upgrade":
            guard arguments.count == 2 else { throw EditorCLIError.argument("Specify a Studio Tool ZIP or Store asset ID.") }
            let upgrading = arguments.first == "upgrade"
            if let id = UUID(uuidString: arguments[1]) {
                report.details = try await EditorCLICloudCommands.installPlugin(id, version: version, at: project, upgrading: upgrading)
            } else {
                guard version == nil else { throw EditorCLIError.argument("--version requires a Store asset ID.") }
                let archive = URL(fileURLWithPath: arguments[1]).standardizedFileURL
                report.details["id"] = try EditorStudioPluginInstaller.install(archive, in: project, requiresExisting: upgrading)
            }
        case "changelog":
            guard arguments.count == 2 else { throw EditorCLIError.argument("Use 'plugin changelog <id>'.") }
            guard let definition = try EditorStudioToolDiscovery.discover(at: project).first(where: { $0.schema.id == arguments[1] }),
                  let changelog = definition.manifest?.changelog else {
                throw EditorCLIError.project("The installed plugin does not include a changelog.")
            }
            report.details = ["id": definition.schema.id, "version": definition.schema.version, "content": changelog]
        case "remove", "uninstall":
            guard arguments.count == 2 else { throw EditorCLIError.argument("Use 'plugin remove <id>'.") }
            guard let definition = try EditorStudioToolDiscovery.discover(at: project).first(where: { $0.schema.id == arguments[1] }) else {
                throw EditorCLIError.project("No installed plugin has ID '\(arguments[1])'.")
            }
            try EditorStudioPluginInstaller.uninstall(definition, in: project)
            report.details["id"] = definition.schema.id
        default:
            throw EditorCLIError.argument("Use 'plugin list|install|upgrade|remove|changelog'.")
        }
    }

    @MainActor
    static func account(_ arguments: [String], report: inout EditorCLIReport) async throws {
        let account = EditorCloudAccount.shared
        try account.synchronizeSelectedProfile()
        switch arguments {
        case [], ["status"]: break
        case ["login"]:
            guard EditorCloudAccount.supportsSignIn else { throw EditorCLIError.environment("Ada Cloud sign-in is unavailable on this host.") }
            try await account.signInOnWebsite()
        case ["logout"]:
            if account.accountID != nil { report.details["remoteRevoked"] = String(try await account.signOutWithRevocation()) }
        case ["accounts"]:
            let profiles = try account.savedProfiles()
            report.entries = profiles.ids.map { id in
                let identifier = id.uuidString.lowercased()
                return ["id": identifier, "active": String(account.accountID?.lowercased() == identifier), "default": String(profiles.preferred == id)]
            }
        case ["switch"]:
            try account.selectProfile(nil)
        case ["default"]:
            report.details["default"] = try account.savedProfiles().preferred?.uuidString.lowercased() ?? ""
        case let words where words.count == 2 && ["switch", "default"].contains(words[0]):
            guard let id = UUID(uuidString: words[1]) else { throw EditorCLIError.argument("Specify an Ada Cloud account UUID.") }
            if words[0] == "switch" {
                try account.selectProfile(id)
            } else {
                try account.preferProfile(id)
                report.details["default"] = id.uuidString.lowercased()
            }
        case ["consumers"]:
            report.entries = EditorCLICloudCommands.sessionEntries(try await account.request("/auth/sessions"))
        case let words where words.count == 2 && words.first == "revoke":
            guard let id = UUID(uuidString: words[1]) else { throw EditorCLIError.argument("Specify a Cloud session UUID.") }
            let response = try await account.request("/auth/sessions/" + id.uuidString.lowercased(), method: "DELETE")
            guard response["revoked"].bool == true else { throw EditorCLIError.environment("Ada Cloud did not confirm session revocation.") }
            report.details["revoked"] = id.uuidString.lowercased()
        default:
            throw EditorCLIError.argument("Use 'auth login|status|accounts|switch|default|logout|consumers|revoke'.")
        }
        report.details["server"] = account.server
        report.details["signedIn"] = String(account.accountID != nil)
        if let id = account.accountID { report.details["accountID"] = id }
    }

    static func analytics(_ arguments: [String], defaults: UserDefaults = .standard) throws -> [String: String] {
        let preference = "AdaStudio.Analytics.UsageOptIn"
        switch arguments {
        case [], ["status"]: break
        case ["opt-in"]: defaults.set(true, forKey: preference)
        case ["opt-out"]: defaults.set(false, forKey: preference)
        default: throw EditorCLIError.argument("Use 'analytics status|opt-in|opt-out'.")
        }
        return ["consent": defaults.bool(forKey: preference) ? "opt-in" : "opt-out", "reportingAvailable": "false"]
    }

    private static func indexEntry(for article: EditorDocumentationArticle) -> [String: String] {
        ["id": article.id, "title": article.title, "section": article.section]
    }

    private static func projectEntry(for reference: EditorProjectReference) -> [String: String] {
        ["id": reference.id, "name": reference.name, "path": reference.path, "pinned": String(reference.pinned == true)]
    }
}
#endif
