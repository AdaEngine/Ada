import Foundation
import Yams

/// One `Tweaks/<name>.tweak` file: presentation and bindings only. Values live in the scene.
struct EditorTweakGroup: Codable, Equatable, Sendable {
    var version = 1
    var title: String
    var scene: String
    var controls: [EditorTweakControl]
}

struct EditorTweakControl: Codable, Equatable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable {
        case number, toggle, color, choice
    }

    struct Option: Codable, Equatable, Sendable {
        var value: String
        var label: String
    }

    struct Targets: Codable, Equatable, Sendable {
        var ids: [String]?
        var name: String?
        var all: Bool?
    }

    var id: String
    var label: String
    var kind: Kind
    var min: Double?
    var max: Double?
    var step: Double?
    var unit: String?
    var options: [Option]?
    var targets: Targets
    var component: String?
    var script: String?
    var field: String
}

/// Why a tweak file or binding cannot be used. Shown in Studio and returned to agents.
struct EditorTweakProblem: Error, LocalizedError, Equatable, Sendable {
    /// Studio shows `L10n.text(reason)`.
    let reason: EditorLocalizedMessage

    /// English text for agents and logs.
    var message: String {
        reason.arguments.enumerated().reduce(reason.key) { $0.replacingOccurrences(of: "{\($1.offset)}", with: $1.element) }
    }

    var errorDescription: String? { message }

    init(_ reason: EditorLocalizedMessage) {
        self.reason = reason
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.message == rhs.message
    }
}

enum EditorTweakLimits {
    static let groups = 64
    static let controls = 32
    static let targets = 1000
    static let options = 64
    static let fileBytes = 256 * 1024
}

extension EditorTweakGroup {
    private static let groupKeys: Set<String> = ["version", "title", "scene", "controls"]
    private static let controlKeys: Set<String> = [
        "id", "label", "kind", "min", "max", "step", "unit", "options", "targets", "component", "script", "field",
    ]

    /// Whether every control was taken out of the file, which means the group is to be removed.
    static func hasNoControls(_ text: String) -> Bool {
        guard text.utf8.count <= EditorTweakLimits.fileBytes, let root = (try? Yams.load(yaml: text)) as? [String: Any] else {
            return false
        }
        return (root["controls"] as? [Any])?.isEmpty == true
    }

    /// Reads and validates a tweak file. Unknown keys are errors, so a file can only hold data Studio understands.
    static func parse(_ text: String) throws -> Self {
        guard text.utf8.count <= EditorTweakLimits.fileBytes else {
            throw EditorTweakProblem("The tweak file is too large.")
        }
        let object: Any?
        do {
            object = try Yams.load(yaml: text)
        } catch {
            throw EditorTweakProblem("The tweak file is not valid YAML.")
        }
        guard let root = object as? [String: Any] else {
            throw EditorTweakProblem("The tweak file is not valid YAML.")
        }
        if let version = root["version"] as? Int, version != 1 {
            throw EditorTweakProblem("This tweak file uses format version \(version). Update Ada Studio to open it.")
        }
        try checkShape(root)
        let group: Self
        do {
            group = try YAMLDecoder().decode(Self.self, from: text)
        } catch {
            throw EditorTweakProblem("A required tweak value is missing or has the wrong type.")
        }
        try group.validate()
        return group
    }

    /// Checks keys and collection sizes before decoding.
    private static func checkShape(_ root: [String: Any]) throws {
        try checkKeys(root, allowed: groupKeys)
        let controls = root["controls"] as? [Any] ?? []
        try checkControlCount(controls.count)
        for case let control as [String: Any] in controls {
            try checkKeys(control, allowed: controlKeys)
            if let options = control["options"] as? [Any] {
                try checkOptionCount(options.count)
                for case let option as [String: Any] in options {
                    try checkKeys(option, allowed: ["value", "label"])
                }
            }
            if let targets = control["targets"] as? [String: Any] {
                try checkKeys(targets, allowed: ["ids", "name", "all"])
                if let ids = targets["ids"] as? [Any] {
                    try checkTargetCount(ids.count)
                }
            }
        }
    }

    private static func checkKeys(_ object: [String: Any], allowed: Set<String>) throws {
        if let key = object.keys.filter({ !allowed.contains($0) }).min() {
            throw EditorTweakProblem("Unknown tweak key: \(key)")
        }
    }

    private static func checkControlCount(_ count: Int) throws {
        guard (1...EditorTweakLimits.controls).contains(count) else {
            throw EditorTweakProblem("A tweak group needs 1 to \(EditorTweakLimits.controls) controls.")
        }
    }

    private static func checkOptionCount(_ count: Int) throws {
        guard (1...EditorTweakLimits.options).contains(count) else {
            throw EditorTweakProblem("A choice needs 1 to \(EditorTweakLimits.options) options.")
        }
    }

    private static func checkTargetCount(_ count: Int) throws {
        guard (1...EditorTweakLimits.targets).contains(count) else {
            throw EditorTweakProblem("A control can target 1 to \(EditorTweakLimits.targets) objects.")
        }
    }

    func validate() throws {
        guard version == 1 else {
            throw EditorTweakProblem("This tweak file uses format version \(version). Update Ada Studio to open it.")
        }
        guard Self.isText(title, upTo: 80) else {
            throw EditorTweakProblem("A tweak group needs a title of up to 80 characters.")
        }
        guard Self.isScenePath(scene) else {
            throw EditorTweakProblem("The scene must be a scene file inside the project.")
        }
        try Self.checkControlCount(controls.count)
        var identifiers: Set<String> = []
        for control in controls {
            guard Self.isText(control.id, upTo: 64), identifiers.insert(control.id).inserted else {
                throw EditorTweakProblem("Control identifiers must be unique: \(control.id)")
            }
            try Self.validate(control)
        }
    }

    private static func validate(_ control: EditorTweakControl) throws {
        guard isText(control.label, upTo: 80) else {
            throw EditorTweakProblem("Control \(control.id) needs a label of up to 80 characters.")
        }
        if control.kind == .number {
            guard let min = control.min, let max = control.max, min.isFinite, max.isFinite, min < max else {
                throw EditorTweakProblem("Control \(control.id) needs min and max, with min below max.")
            }
            if let step = control.step, !(step.isFinite && step > 0) {
                throw EditorTweakProblem("Control \(control.id) needs a positive step.")
            }
            if let unit = control.unit, unit.count > 12 {
                throw EditorTweakProblem("Control \(control.id) has a unit longer than 12 characters.")
            }
        } else if control.min != nil || control.max != nil || control.step != nil || control.unit != nil {
            throw EditorTweakProblem("Control \(control.id): only numbers have a range, step or unit.")
        }
        if control.kind == .choice {
            let options = control.options ?? []
            try checkOptionCount(options.count)
            guard Set(options.map(\.value)).count == options.count, options.allSatisfy({ isText($0.label, upTo: 80) }) else {
                throw EditorTweakProblem("Control \(control.id) needs different option values with labels.")
            }
        } else if control.options != nil {
            throw EditorTweakProblem("Control \(control.id): only a choice has options.")
        }
        try validateBinding(control)
    }

    private static func validateBinding(_ control: EditorTweakControl) throws {
        let targets = control.targets
        let selectors = [targets.ids != nil, targets.name != nil, targets.all != nil].filter { $0 }.count
        guard selectors == 1, targets.all != false, targets.name?.isEmpty != true, targets.ids?.contains("") != true else {
            throw EditorTweakProblem("Control \(control.id) needs exactly one of ids, name or all.")
        }
        if let ids = targets.ids {
            try checkTargetCount(ids.count)
        }
        let owners = [control.component, control.script].compactMap { $0 }
        guard owners.count == 1, owners.allSatisfy({ !$0.isEmpty }) else {
            throw EditorTweakProblem("Control \(control.id) needs either a component or a script.")
        }
        guard !control.field.isEmpty else {
            throw EditorTweakProblem("Control \(control.id) needs a field.")
        }
    }

    private static func isText(_ value: String, upTo limit: Int) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && value.count <= limit
    }

    private static func isScenePath(_ path: String) -> Bool {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        return !path.contains("\\") && !path.contains(":")
            && components.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
            && ["ascn", "scene", "scn"].contains(URL(fileURLWithPath: path).pathExtension.lowercased())
    }

    func encodedYAML() throws -> String {
        try YAMLEncoder().encode(self)
    }
}
