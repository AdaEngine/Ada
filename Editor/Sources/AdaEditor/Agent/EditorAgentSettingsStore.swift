import Foundation
import Observation

struct EditorAgentArgumentDraft: Identifiable {
    let id = UUID()
    var text = ""
}

struct EditorAgentVariableDraft: Identifiable {
    let id = UUID()
    var name = ""
    var value = ""
    var savedName: String?

    var launchName: String {
        name == savedName ? name : name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum EditorAgentConnectionField: Hashable {
    case argument(UUID)
    case variableName(UUID)
    case variableValue(UUID)
    case addArgument
    case addVariable
}

struct EditorAgentConnectionIssue: Error {
    let field: EditorAgentConnectionField
    let message: String
}

struct EditorAgentConnectionFocus: Equatable {
    let field: EditorAgentConnectionField
    let revision = UUID()
}

/// App-wide connection preferences. Project files remain readable for one-time migration.
@Observable
@MainActor
final class EditorAgentSettingsStore {
    static let directory = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("AdaEditor/Agents", isDirectory: true)
    static let shared = EditorAgentSettingsStore(fileURL: directory.appendingPathComponent("settings.json"))

    private(set) var configuration = AdaProjectAgent()
    var agentEnabled = false
    var agentCommand = ""
    var arguments: [EditorAgentArgumentDraft] = []
    var agentWorkingDirectory = ""
    var variables: [EditorAgentVariableDraft] = []
    var agentSkillsDirectories: [String] = []
    var agentPermissionMode = AdaProjectAgentPermissionMode.allowOnce
    private(set) var loadError: String?
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private var hasSavedSettings = false

    /// A nil URL provides an isolated in-memory store for previews and tests.
    init(fileURL: URL? = nil) {
        self.fileURL = fileURL
        if let fileURL, FileManager.default.fileExists(atPath: fileURL.path) {
            hasSavedSettings = true
            do {
                configuration = try JSONDecoder().decode(AdaProjectAgent.self, from: Data(contentsOf: fileURL))
            } catch {
                loadError = "Unable to load global agent settings: \(error.localizedDescription)"
            }
        }
        loadDraft()
    }

    func migrateIfNeeded(_ legacy: AdaProjectAgent) throws {
        guard !hasSavedSettings, legacy.target.command?.isEmpty == false else {
            return
        }
        try save(legacy)
    }

    func save(_ configuration: AdaProjectAgent) throws {
        if let fileURL {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(configuration).write(to: fileURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        }
        self.configuration = configuration
        hasSavedSettings = true
        loadError = nil
        loadDraft()
    }

    func validatedLaunchInputs() throws(EditorAgentConnectionIssue) -> (arguments: [String], environment: [String: String]) {
        var launchArguments: [String] = []
        for argument in arguments {
            guard !argument.text.contains("\0") else {
                throw EditorAgentConnectionIssue(field: .argument(argument.id), message: "An argument cannot contain a null character.")
            }
            launchArguments.append(argument.text)
        }

        var environment: [String: String] = [:]
        for variable in variables {
            let name = variable.launchName
            let nameField = EditorAgentConnectionField.variableName(variable.id)
            guard !variable.name.contains("="), !variable.name.contains(where: \.isNewline), !variable.name.contains("\0") else {
                throw EditorAgentConnectionIssue(field: nameField, message: "A variable name cannot contain an equals sign, line break, or null character.")
            }
            guard !name.isEmpty else {
                throw EditorAgentConnectionIssue(field: nameField, message: "Enter a variable name.")
            }
            guard environment[name] == nil else {
                throw EditorAgentConnectionIssue(field: nameField, message: "A variable with this name already exists.")
            }
            guard !variable.value.contains("\0") else {
                throw EditorAgentConnectionIssue(field: .variableValue(variable.id), message: "A variable value cannot contain a null character.")
            }
            environment[name] = variable.value
        }
        return (launchArguments, environment)
    }

    private func loadDraft() {
        agentEnabled = configuration.enabled
        agentCommand = configuration.target.command ?? ""
        arguments = configuration.target.arguments.map { EditorAgentArgumentDraft(text: $0) }
        agentWorkingDirectory = configuration.target.cwd ?? ""
        variables = configuration.target.environment
            .sorted { $0.key < $1.key }
            .map { EditorAgentVariableDraft(name: $0.key, value: $0.value, savedName: $0.key) }
        agentSkillsDirectories = configuration.skillsDirectories
        agentPermissionMode = configuration.permissionMode
    }
}
