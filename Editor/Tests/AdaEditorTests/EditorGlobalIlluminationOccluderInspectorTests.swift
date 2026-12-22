@_spi(Internal) @testable import AdaApp
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) @testable import AdaUI
import Math
import MCP
import Testing

@testable import AdaEditor

/// The inspector shows the values the engine uses for `GlobalIlluminationOccluder3D`, and "Same as occluder"
/// keeps `contributesLight` out of the scene so that it keeps following `isOccluder`.
@MainActor
@Suite("Global illumination occluder inspector")
struct GlobalIlluminationOccluderInspectorTests {
    private let occluder = String(reflecting: GlobalIlluminationOccluder3D.self)

    private var scene: String {
        """
        format: ada.scene
        schemaVersion: 1
        scene:
          id: occluders
          name: Occluders
        entities:
        - id: wall
          name: Wall
          enabled: true
          components:
            \(occluder): {}
        - id: curtain
          name: Curtain
          enabled: true
          components:
            \(occluder):
              isOccluder: true
              contributesLight: false
        """
    }

    private func descriptor() throws -> EditorComponentDescriptor {
        EditorComponentRegistry.registerBuiltIns()
        return try #require(EditorComponentRegistry.descriptor(named: occluder))
    }

    private func field(_ key: String) throws -> EditorComponentField {
        try #require(try descriptor().fields.first { $0.key == key })
    }

    private func payload(_ model: EditorSceneModel, entity: String) throws -> EditorComponentPayload {
        try #require(model.entities.first { $0.id == entity }?.components[occluder])
    }

    private func runtimeOccluder(_ payload: EditorComponentPayload) throws -> GlobalIlluminationOccluder3D {
        try #require(try EditorComponentRegistry.decode(typeName: occluder, payload: payload) as? GlobalIlluminationOccluder3D)
    }

    @Test("A new occluder blocks light and its contribution follows the occluder")
    func newComponentShowsTheEngineDefaults() throws {
        let descriptor = try descriptor()
        let payload = descriptor.makeDefaultPayload()

        #expect(descriptor.category == "3D")
        #expect(descriptor.displayName == "Global Illumination Occluder 3D")
        #expect(payload == ["isOccluder": .bool(true)])
        #expect(try field("isOccluder").displayValue(in: payload) == "true")
        #expect(try field("contributesLight").displayValue(in: payload) == EditorComponentRegistry.followsOccluderValue)
    }

    @Test("An occluder saved without values shows the values the engine uses")
    func emptyPayloadShowsTheEngineDefaults() throws {
        let payload: EditorComponentPayload = [:]

        #expect(try field("isOccluder").displayValue(in: payload) == "true")
        #expect(try field("contributesLight").displayValue(in: payload) == EditorComponentRegistry.followsOccluderValue)
        #expect(try runtimeOccluder(payload).contributesLight)
    }

    @Test("Contributes light offers Same as occluder, Yes and No in the shared dropdown")
    func contributionIsAThreeStateChoice() throws {
        let contribution = try field("contributesLight")

        #expect(contribution.kind == .enumeration([EditorComponentRegistry.followsOccluderValue, "true", "false"]))
        #expect(contribution.enumerationLabels["true"] == "Yes")
        #expect(contribution.enumerationLabels["false"] == "No")
        #expect(contribution.enumerationLabels[EditorComponentRegistry.followsOccluderValue] == "Same as occluder")
    }

    @Test("The Same as occluder option names the value it currently gives")
    func followOptionNamesTheEffectiveValue() throws {
        let contribution = try field("contributesLight")
        let follow = EditorComponentRegistry.followsOccluderValue

        let blocking = EditorComponentRegistry.occluderFieldForInspector(contribution, in: ["isOccluder": .bool(true)])
        let passing = EditorComponentRegistry.occluderFieldForInspector(contribution, in: ["isOccluder": .bool(false)])
        let unset = EditorComponentRegistry.occluderFieldForInspector(contribution, in: [:])

        #expect(blocking.enumerationLabels[follow] == "Same as occluder (Yes)")
        #expect(passing.enumerationLabels[follow] == "Same as occluder (No)")
        #expect(unset.enumerationLabels[follow] == "Same as occluder (Yes)")
        #expect(EditorComponentRegistry.occluderFieldForInspector(try field("isOccluder"), in: [:]) == (try field("isOccluder")))
    }

    @Test("Yes and No pin the contribution; Same as occluder removes it from the payload")
    func choosingAContributionWritesThePayload() throws {
        let contribution = try field("contributesLight")
        var payload: EditorComponentPayload = ["isOccluder": .bool(true)]

        contribution.write("false", to: &payload)
        #expect(payload["contributesLight"] == .bool(false))
        #expect(contribution.displayValue(in: payload) == "false")

        contribution.write("true", to: &payload)
        #expect(payload["contributesLight"] == .bool(true))
        #expect(contribution.displayValue(in: payload) == "true")

        contribution.write(EditorComponentRegistry.followsOccluderValue, to: &payload)
        #expect(payload["contributesLight"] == nil)
        #expect(payload == ["isOccluder": .bool(true)])
    }

    @Test("Same as occluder survives saving the scene, and the object then follows the occluder at runtime")
    func followingRoundTripsThroughTheSceneFile() throws {
        EditorComponentRegistry.registerBuiltIns()
        let original = try EditorSceneModel.decode(from: scene)
        var edited = original
        edited.updateField(typeName: occluder, field: try field("contributesLight"), value: EditorComponentRegistry.followsOccluderValue, in: "curtain")
        edited.updateField(typeName: occluder, field: try field("isOccluder"), value: "false", in: "curtain")

        let saved = try EditorSceneModel.decode(from: try edited.encodedYAML(updatingEntitiesFrom: original, in: scene))

        let curtain = try payload(saved, entity: "curtain")
        #expect(curtain["contributesLight"] == nil)
        #expect(try field("contributesLight").displayValue(in: curtain) == EditorComponentRegistry.followsOccluderValue)
        let runtime = try runtimeOccluder(curtain)
        #expect(runtime.isOccluder == false)
        #expect(runtime.contributesLight == false)
        #expect(try field("isOccluder").displayValue(in: try payload(saved, entity: "wall")) == "true")
    }

    @Test("A pinned contribution survives saving the scene and reaches the runtime component")
    func pinnedContributionRoundTripsThroughTheSceneFile() throws {
        EditorComponentRegistry.registerBuiltIns()
        let original = try EditorSceneModel.decode(from: scene)
        var edited = original
        edited.updateField(typeName: occluder, field: try field("isOccluder"), value: "false", in: "wall")
        edited.updateField(typeName: occluder, field: try field("contributesLight"), value: "true", in: "wall")

        let saved = try EditorSceneModel.decode(from: try edited.encodedYAML(updatingEntitiesFrom: original, in: scene))

        let wall = try payload(saved, entity: "wall")
        #expect(wall == ["isOccluder": .bool(false), "contributesLight": .bool(true)])
        let runtime = try runtimeOccluder(wall)
        #expect(runtime.isOccluder == false)
        #expect(runtime.contributesLight)
        #expect(try payload(saved, entity: "curtain")["contributesLight"] == .bool(false))
    }

    @Test("The inspector section names what Same as occluder gives and follows the Occluder toggle")
    func inspectorSectionFollowsTheOccluderToggle() throws {
        EditorComponentRegistry.registerBuiltIns()
        var model = try EditorSceneModel.decode(from: scene)
        let viewport = EditorSceneViewportModel()
        defer { viewport.disconnect() }
        func contribution() throws -> EditorInspectorSidebarViewModel.ComponentField {
            let selected = try #require(viewport.selectedEntityViewModel(editorID: "wall", model: model))
            let section = try #require(selected.components.first { $0.typeName == occluder })
            return try #require(section.fields.first { $0.field.key == "contributesLight" })
        }
        let follow = EditorComponentRegistry.followsOccluderValue

        #expect(try contribution().value == follow)
        #expect(try contribution().field.enumerationLabels[follow] == "Same as occluder (Yes)")

        model.updateField(typeName: occluder, field: try field("isOccluder"), value: "false", in: "wall")
        #expect(try contribution().value == follow)
        #expect(try contribution().field.enumerationLabels[follow] == "Same as occluder (No)")
    }

    @Test("Agent tools describe Contributes light as an optional Boolean, not as its dropdown values")
    func agentToolsDescribeTheOptionalBoolean() throws {
        let result = try EditorAgentKnowledge.query(name: "editor.components.describe", arguments: ["query": .string("GlobalIlluminationOccluder3D")])
        let components = try #require(result["components"] as? [[String: Any]])
        let component = try #require(components.first { $0["typeName"] as? String == occluder })
        let fields = try #require(component["fields"] as? [[String: Any]])
        let contribution = try #require(fields.first { $0["name"] as? String == "contributesLight" })
        #expect(contribution["kind"] as? String == "optionalBool")
        #expect(contribution["values"] as? [String] == ["true", "false"])
        #expect((contribution["unset"] as? String)?.contains("Omit the key") == true)
        let occluderField = try #require(fields.first { $0["name"] as? String == "isOccluder" })
        #expect(occluderField["kind"] as? String == "bool")
    }

    @Test("A long component name wraps and the header grows instead of pushing out the chevron")
    func longNameWrapsInTheHeader() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "OccluderInspectorHeader")))
        }
        let descriptor = try descriptor()
        let payload = descriptor.makeDefaultPayload()
        let name = "Препятствие для глобального освещения 3D"
        let inspector = EditorInspectorSidebarViewModel()
        let section = EditorInspectorSidebarViewModel.ComponentSection(
            typeName: occluder,
            displayName: name,
            fields: descriptor.fields.map { .init(typeName: occluder, field: $0, value: $0.displayValue(in: payload)) },
            canRemove: true
        )
        let wall = EditorInspectorSidebarViewModel.SelectedEntity(
            editorID: "wall",
            name: "Wall",
            componentNames: [],
            transformFields: [],
            components: [section],
            addableComponents: [],
            gizmo: nil,
            hasExplicitGizmo: false
        )
        inspector.selectEntity(wall)
        let container = UIContainerView(rootView: EditorInspectorSidebar(viewModel: inspector).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 260, height: 900)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()

        let header = try container.uiNode(matching: UINodeSelector.accessibilityIdentifier("AdaEditor.Inspector.ToggleComponent.\(occluder)")).absoluteFrame
        let remove = try container.uiNode(matching: UINodeSelector.accessibilityIdentifier("AdaEditor.Inspector.RemoveComponent.\(occluder)")).absoluteFrame
        let texts = container.viewTree.rootNode.uiCollectNodes { $0 is TextViewNode }.compactMap { $0 as? TextViewNode }
        let title = try #require(texts.first { $0.selectableText == name }).visualAbsoluteFrame()
        let firstLabel = try #require(texts.first { $0.selectableText == "Occluder" }).visualAbsoluteFrame()

        #expect(title.height > 25, "The name wraps onto a second line in a narrow inspector")
        #expect(header.minY <= title.minY && title.maxY <= header.maxY, "The header grows to hold every line of the name")
        #expect(header.minX < title.minX, "The chevron stays before the name")
        #expect(title.maxX <= remove.minX)
        #expect(firstLabel.minY >= header.maxY)
    }
}
