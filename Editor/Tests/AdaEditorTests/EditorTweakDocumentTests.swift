import Foundation
import Testing

@testable import AdaEditor

@Suite("Tweak files")
struct EditorTweakDocumentTests {
    static let valid = """
        version: 1
        title: Torches
        scene: Assets/Scenes/Cave.ascn
        controls:
          - id: brightness
            label: Brightness
            kind: number
            min: 0
            max: 8
            step: 0.1
            targets: { name: "Torch*" }
            component: PointLightComponent
            field: intensity
          - id: cooldown
            label: Cooldown
            kind: number
            min: 0
            max: 20
            unit: s
            targets: { ids: ["player"] }
            script: SlideController
            field: cooldown
        """

    @Test func parsesTheDocumentedExample() throws {
        let group = try EditorTweakGroup.parse(Self.valid)
        #expect(group.title == "Torches")
        #expect(group.controls.map(\.id) == ["brightness", "cooldown"])
        #expect(group.controls[0].targets.name == "Torch*")
        #expect(group.controls[1].script == "SlideController")
        #expect(try EditorTweakGroup.parse(group.encodedYAML()) == group)
    }

    @Test(arguments: [
        ("version: 1", "version: 2"),
        ("title: Torches", "title: \"\""),
        ("scene: Assets/Scenes/Cave.ascn", "scene: ../Outside.ascn"),
        ("scene: Assets/Scenes/Cave.ascn", "scene: /etc/passwd.ascn"),
        ("scene: Assets/Scenes/Cave.ascn", "scene: Assets/notes.txt"),
        ("    max: 8", "    max: 0"),
        ("    step: 0.1", "    step: -1"),
        ("kind: number\n    min: 0\n    max: 8", "kind: toggle\n    min: 0\n    max: 8"),
        ("targets: { name: \"Torch*\" }", "targets: {}"),
        ("targets: { name: \"Torch*\" }", "targets: { name: \"Torch*\", all: true }"),
        ("targets: { name: \"Torch*\" }", "targets: { name: \"Torch*\" }\n    command: rm"),
        ("component: PointLightComponent", "component: PointLightComponent\n    script: Extra"),
        ("id: cooldown", "id: brightness"),
        ("title: Torches", "title: Torches\nrun: build.sh"),
    ])
    func rejectsInvalidContent(original: String, replacement: String) {
        let text = Self.valid.replacingOccurrences(of: original, with: replacement)
        #expect(text != Self.valid)
        #expect(throws: EditorTweakProblem.self) { try EditorTweakGroup.parse(text) }
    }

    @Test func enforcesControlAndTargetLimits() throws {
        var group = try EditorTweakGroup.parse(Self.valid)
        group.controls[1].targets.ids = (0...EditorTweakLimits.targets).map(String.init)
        #expect(throws: EditorTweakProblem.self) { try group.validate() }
        group = try EditorTweakGroup.parse(Self.valid)
        group.controls = (0...EditorTweakLimits.controls).map { index in
            var control = group.controls[0]
            control.id = "control\(index)"
            return control
        }
        #expect(throws: EditorTweakProblem.self) { try group.validate() }
    }

    @Test func storesGroupsInTheProjectAndKeepsUnreadableFilesUntouched() throws {
        let root = try temporaryProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EditorTweakStore(projectURL: root)
        #expect(store.load().isEmpty)
        let group = try EditorTweakGroup.parse(Self.valid)
        try store.save(group, name: "torches")
        let newer = "version: 2\ntitle: Water\n"
        let newerURL = store.directoryURL.appendingPathComponent("water.tweak")
        try FileManager.default.createDirectory(at: store.directoryURL, withIntermediateDirectories: true)
        try newer.write(to: newerURL, atomically: true, encoding: .utf8)
        let files = store.load()
        #expect(files.map(\.name) == ["torches", "water"])
        #expect(files.first?.group == group)
        #expect(files.last?.group == nil)
        #expect(files.last?.problem != nil)
        #expect(try String(contentsOf: newerURL, encoding: .utf8) == newer)
        try store.remove(name: "torches")
        #expect(store.load().map(\.name) == ["water"])
    }

    @Test(arguments: ["../escape", "a/b", "", "with space"])
    func rejectsUnsafeNames(name: String) throws {
        let root = try temporaryProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let group = try EditorTweakGroup.parse(Self.valid)
        #expect(throws: EditorTweakProblem.self) { try EditorTweakStore(projectURL: root).save(group, name: name) }
    }

    @Test func limitsTheNumberOfGroups() throws {
        let root = try temporaryProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EditorTweakStore(projectURL: root)
        let group = try EditorTweakGroup.parse(Self.valid)
        for index in 0..<EditorTweakLimits.groups {
            try store.save(group, name: "group\(index)")
        }
        try store.save(group, name: "group0")
        #expect(throws: EditorTweakProblem.self) { try store.save(group, name: "overflow") }
    }

    private func temporaryProject() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tweaks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }
}
