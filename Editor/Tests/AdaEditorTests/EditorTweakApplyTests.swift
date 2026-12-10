@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@Suite("Tweak bindings", .serialized)
@MainActor
struct EditorTweakApplyTests {
    private let light = EditorBuiltInComponentType.pointLight3D
    private let light2D = EditorBuiltInComponentType.light2D
    private let scripts = [
        EditorScriptableObjectDescriptor(
            fields: [
                .init(name: "cooldown", defaultValue: .double(1), kind: .float),
                .init(name: "pace", defaultValue: .string("slow"), kind: .enumeration(["slow", "fast"])),
            ],
            identifier: "game.slide",
            name: "SlideController",
            requiredComponentTypeNames: [],
            sourcePath: "Assets/Slide.ada",
            version: 1
        )
    ]

    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "Tweaks")))
        }
        EditorComponentRegistry.registerBuiltIns()
    }

    @Test func targetsFollowTheNamePatternAndTheComponent() {
        let binding = resolve(number(.init(name: "Torch*")))
        #expect(binding.targets == ["a", "b"])
        #expect(binding.typeName == light)
        #expect(binding.state == .ready("2"))
        #expect(resolve(number(.init(name: "torch*"))).targets.isEmpty)
        #expect(resolve(number(.init(name: "Torch ?"))).targets == ["a", "b"])
    }

    @Test func targetsCanBeEveryOwnerOrAnExplicitList() {
        #expect(resolve(number(.init(all: true))).targets == ["a", "b", "c"])
        #expect(resolve(number(.init(ids: ["c", "missing", "sign"]))).targets == ["c"])
    }

    @Test func differentValuesAreReportedAsMixed() {
        #expect(resolve(number(.init(all: true))).state == .mixed)
    }

    @Test func missingStoredValuesUseTheComponentDefault() {
        var control = number(.init(ids: ["a"]))
        control.field = "range"
        #expect(resolve(control).state == .ready("10"))
    }

    @Test(arguments: [
        ("name", "Nope*"), ("component", "MissingComponent"), ("field", "brightness"), ("kind", "toggle"), ("script", "Missing"),
    ])
    func unusableBindingsAreBroken(part: String, value: String) {
        var control = number(.init(name: "Torch*"))
        switch part {
        case "name": control.targets.name = value
        case "component": control.component = value
        case "field": control.field = value
        case "kind": control.kind = .toggle
        default:
            control.component = nil
            control.script = value
        }
        guard case .broken = resolve(control).state else {
            Issue.record("Expected a broken binding")
            return
        }
        var scene = scene()
        #expect(throws: EditorTweakProblem.self) { try EditorTweakWriter.apply("1", control: control, to: &scene, scripts: scripts) }
        #expect(scene == self.scene())
    }

    @Test func writingANumberChangesEveryTargetAndNothingElse() throws {
        var scene = scene()
        #expect(try apply("3.5", number(.init(name: "Torch*")), to: &scene) == 2)
        #expect(value("intensity", of: "a", in: scene)?.doubleValue == 3.5)
        #expect(value("intensity", of: "b", in: scene)?.doubleValue == 3.5)
        #expect(value("intensity", of: "c", in: scene)?.doubleValue == 5)
    }

    @Test func numbersStayInsideTheRangeAndMatchTheFieldType() throws {
        var scene = scene()
        try apply("100", number(.init(ids: ["a"])), to: &scene)
        #expect(value("intensity", of: "a", in: scene)?.doubleValue == 8)
        var priority = number(.init(ids: ["a"]))
        priority.field = "shadowPriority"
        try apply("2.6", priority, to: &scene)
        #expect(value("shadowPriority", of: "a", in: scene) == .int(3))
        #expect(throws: EditorTweakProblem.self) { try apply("nan", priority, to: &scene) }
    }

    @Test func togglesWriteBooleans() throws {
        var scene = scene()
        var control = number(.init(all: true))
        (control.kind, control.min, control.max, control.field) = (.toggle, nil, nil, "castShadows")
        try apply("false", control, to: &scene)
        #expect(value("castShadows", of: "c", in: scene) == .bool(false))
        #expect(resolve(control, in: scene).state == .ready("false"))
    }

    @Test func colourOnRadianceKeepsBrightnessAboveOne() throws {
        var scene = scene()
        var control = number(.init(name: "Torch*"))
        (control.kind, control.min, control.max, control.field) = (.color, nil, nil, "radiance")
        #expect(resolve(control, in: scene).state == .mixed)
        try apply("1, 0.5, 0, 1", control, to: &scene)
        expectClose(radiance(of: "a", in: scene), [1, 0.2140, 0])
        expectClose(radiance(of: "b", in: scene), [4, 0.8561, 0])
        guard case let .ready(shown) = resolve(control, in: scene).state else {
            Issue.record("Expected one shared colour")
            return
        }
        expectClose(shown.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }, [1, 0.5, 0, 1])
    }

    @Test func colourFieldsStoreTheChosenColour() throws {
        var scene = scene()
        var control = number(.init(all: true))
        (control.kind, control.min, control.max, control.field, control.component) = (.color, nil, nil, "color", light2D)
        try apply("0.5, 0.25, 0.125, 1", control, to: &scene)
        let stored = scene.entities.first { $0.id == "lamp2d" }?.components[light2D]?["color"]
        expectClose(stored?.colorComponents ?? [], [0.5, 0.25, 0.125, 1])
    }

    @Test func aColourWithoutAlphaKeepsEachAlpha() throws {
        var scene = scene()
        var control = number(.init(all: true))
        (control.kind, control.min, control.max, control.field, control.component) = (.color, nil, nil, "color", light2D)
        try apply("1, 1, 1, 0.5", control, to: &scene)
        try? EditorTweakWriter.apply("0.5, 0.25, 0.125", control: control, to: &scene, scripts: scripts)
        let stored = scene.entities.first { $0.id == "lamp2d" }?.components[light2D]?["color"]
        expectClose(stored?.colorComponents ?? [], [0.5, 0.25, 0.125, 0.5])
    }

    @Test func blackDoesNotEraseTheBrightnessOfALight() {
        var scene = scene()
        var control = number(.init(name: "Torch*"))
        (control.kind, control.min, control.max, control.field) = (.color, nil, nil, "radiance")
        #expect(throws: EditorTweakProblem.self) { try apply("0, 0, 0, 1", control, to: &scene) }
        expectClose(radiance(of: "b", in: scene), [4, 2, 0])
    }

    @Test func scriptFieldsAreReadAndWritten() throws {
        var scene = scene()
        var control = number(.init(all: true))
        (control.component, control.script, control.field, control.max) = (nil, "SlideController", "cooldown", 20)
        #expect(resolve(control, in: scene).state == .ready("3"))
        #expect(resolve(control, in: scene).typeName == "game.slide")
        try apply("5", control, to: &scene)
        #expect(resolve(control, in: scene).state == .ready("5"))

        (control.kind, control.min, control.max, control.field) = (.choice, nil, nil, "pace")
        control.options = [.init(value: "slow", label: "Slow"), .init(value: "fast", label: "Fast")]
        #expect(resolve(control, in: scene).state == .ready("slow"))
        try apply("fast", control, to: &scene)
        #expect(resolve(control, in: scene).state == .ready("fast"))
        #expect(throws: EditorTweakProblem.self) { try apply("sprint", control, to: &scene) }
        control.options = [.init(value: "sprint", label: "Sprint")]
        guard case .broken = resolve(control, in: scene).state else {
            Issue.record("An option outside the field values must be broken")
            return
        }
    }

    private func number(_ targets: EditorTweakControl.Targets) -> EditorTweakControl {
        EditorTweakControl(id: "value", label: "Value", kind: .number, min: 0, max: 8, targets: targets, component: "PointLightComponent", field: "intensity")
    }

    private func resolve(_ control: EditorTweakControl, in scene: EditorSceneModel? = nil) -> EditorTweakBinding {
        EditorTweakResolver.resolve(control, in: scene ?? self.scene(), scripts: scripts)
    }

    @discardableResult
    private func apply(_ value: String, _ control: EditorTweakControl, to scene: inout EditorSceneModel) throws -> Int {
        try EditorTweakWriter.apply(value, control: control, to: &scene, scripts: scripts)
    }

    private func value(_ field: String, of id: String, in scene: EditorSceneModel) -> EditorSceneValue? {
        scene.entities.first { $0.id == id }?.components[light]?[field]
    }

    private func radiance(of id: String, in scene: EditorSceneModel) -> [Double] {
        guard case let .array(values)? = value("radiance", of: id, in: scene) else {
            return []
        }
        return values.compactMap(\.doubleValue)
    }

    private func expectClose(_ actual: [Double], _ expected: [Double]) {
        #expect(actual.count == expected.count)
        #expect(zip(actual, expected).allSatisfy { abs($0 - $1) < 0.002 }, "\(actual) is not \(expected)")
    }

    private func scene() -> EditorSceneModel {
        func entity(_ id: String, _ name: String, _ components: [String: EditorComponentPayload]) -> EditorSceneEntity {
            EditorSceneEntity(id: id, name: name, enabled: true, components: components)
        }
        func torch(_ intensity: Double, _ color: [Double]) -> [String: EditorComponentPayload] {
            [light: ["intensity": .double(intensity), "radiance": .array(color.map(EditorSceneValue.double))]]
        }
        let slide: EditorSceneValue = .object(["type": .string("game.slide"), "version": .int(1), "payload": .object(["cooldown": .double(3)])])
        return EditorSceneModel(
            scene: .init(id: "scene", name: "Cave"),
            entities: [
                entity("a", "Torch A", torch(2, [1, 1, 1])),
                entity("b", "Torch B", torch(2, [4, 2, 0])),
                entity("c", "Lamp", torch(5, [1, 1, 1])),
                entity("sign", "Torch Sign", [:]),
                entity("lamp2d", "Lamp 2D", [light2D: [:]]),
                entity("player", "Player", [EditorBuiltInComponentType.scriptableComponents: ["scripts": .array([slide])]]),
            ]
        )
    }
}
