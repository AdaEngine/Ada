@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@Suite("Tweaks panel", .serialized)
@MainActor
struct EditorTweaksPanelTests {
    private static let path = "Assets/Scenes/Cave.ascn"
    private static let documentID = "scene:Assets/Scenes/Cave.ascn"
    private static let light = EditorBuiltInComponentType.pointLight3D

    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "TweaksPanel")))
        }
        EditorComponentRegistry.registerBuiltIns()
    }

    @Test func loadsGroupsAndResolvesThemAgainstTheOpenScene() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        #expect(fixture.tweaks.files.map(\.name) == ["torches"])
        let group = try fixture.group()
        #expect(fixture.tweaks.binding(for: group.controls[0], in: group)?.state == .ready("2"))
        var elsewhere = group
        elsewhere.scene = "Assets/Scenes/Other.ascn"
        #expect(fixture.tweaks.binding(for: group.controls[0], in: elsewhere) == nil)
    }

    @Test func aDragPreviewsWithoutHistoryAndEndsAsOneUndoStep() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = try fixture.group()
        let original = fixture.document.content
        fixture.tweaks.preview("4", control: group.controls[0], in: group)
        fixture.tweaks.preview("5", control: group.controls[0], in: group)
        #expect(fixture.value("intensity") == 5)
        #expect(fixture.undoCount == 0)
        #expect(fixture.edits == 0)
        fixture.tweaks.commit("6", control: group.controls[0], in: group)
        #expect(fixture.value("intensity") == 6)
        #expect(fixture.undoCount == 1)
        #expect(fixture.edits == 1)
        #expect(fixture.workbench.performDocumentHistory(redo: false))
        #expect(fixture.value("intensity") == 2)
        #expect(fixture.document.content == original)
    }

    @Test func aDragStepSkipsTheYAMLRewriteAndTheReleaseWritesTheSceneFormat() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = try fixture.group()
        fixture.tweaks.preview("4", control: group.controls[0], in: group)
        // JSON is also valid YAML and far cheaper to write for every step of a drag.
        #expect(fixture.document.content.hasPrefix("{"))
        let dragged = EditorSceneFileLoader.model(from: fixture.document.content)
        #expect(dragged?.entities.map(\.id) == fixture.document.sceneModel?.entities.map(\.id))
        #expect(dragged?.entities.first { $0.id == "torch" }?.components[Self.light]?["intensity"]?.doubleValue == 4)
        fixture.tweaks.commit("6", control: group.controls[0], in: group)
        #expect(!fixture.document.content.hasPrefix("{"))
        #expect(EditorSceneFileLoader.model(from: fixture.document.content) == fixture.document.sceneModel)
        #expect(fixture.value("intensity") == 6)
    }

    @Test func aTypedValueIsOneUndoStep() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = try fixture.group()
        fixture.tweaks.commit("3", control: group.controls[0], in: group)
        #expect(fixture.value("intensity") == 3)
        #expect(fixture.undoCount == 1)
        #expect(fixture.document.isDirty)
    }

    @Test func fieldsTheViewportCannotUpdateInPlaceApplyOnRelease() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = try fixture.group()
        fixture.tweaks.preview("9", control: group.controls[2], in: group)
        #expect(fixture.cooldown() == 3)
        fixture.tweaks.commit("9", control: group.controls[2], in: group)
        #expect(fixture.cooldown() == 9)
        #expect(fixture.undoCount == 1)
    }

    @Test func draggingBackToTheStartLeavesNoStep() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = try fixture.group()
        let original = fixture.document.content
        fixture.tweaks.preview("5", control: group.controls[0], in: group)
        #expect(fixture.value("intensity") == 5)
        fixture.tweaks.commit("2", control: group.controls[0], in: group)
        #expect(fixture.undoCount == 0)
        #expect(!fixture.document.isDirty)
        #expect(fixture.document.content == original)
    }

    @Test func anotherSceneEditFirstEndsTheDrag() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = try fixture.group()
        let original = fixture.document.content
        fixture.tweaks.preview("5", control: group.controls[0], in: group)
        fixture.workbench.addEntity(to: Self.documentID)
        #expect(fixture.undoCount == 2)
        fixture.tweaks.finishInteraction()
        #expect(fixture.undoCount == 2)
        #expect(fixture.workbench.performDocumentHistory(redo: false))
        #expect(fixture.value("intensity") == 5)
        #expect(fixture.workbench.performDocumentHistory(redo: false))
        #expect(fixture.document.content == original)
    }

    @Test func undoAndSaveDuringADragKeepTheDraggedStep() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = try fixture.group()
        fixture.tweaks.preview("5", control: group.controls[0], in: group)
        #expect(fixture.workbench.saveActiveDocument())
        #expect(fixture.undoCount == 1)
        fixture.tweaks.preview("7", control: group.controls[0], in: group)
        #expect(fixture.workbench.performDocumentHistory(redo: false))
        #expect(fixture.value("intensity") == 5)
    }

    @Test func anotherControlEndsThePreviousDrag() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = try fixture.group()
        fixture.tweaks.preview("5", control: group.controls[0], in: group)
        fixture.tweaks.preview("20", control: group.controls[1], in: group)
        #expect(fixture.value("intensity") == 5)
        #expect(fixture.value("range") == 20)
        fixture.tweaks.finishInteraction()
        #expect(fixture.undoCount == 2)
    }

    @Test func aColourDragKeepsTheBrightnessFromBeforeTheDrag() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = try fixture.group()
        fixture.tweaks.preview("0, 0, 0, 1", control: group.controls[3], in: group)
        fixture.tweaks.commit("1, 1, 1, 1", control: group.controls[3], in: group)
        guard case let .array(radiance)? = fixture.payload()["radiance"] else {
            Issue.record("Radiance is missing")
            return
        }
        #expect(radiance.compactMap(\.doubleValue) == [4, 4, 4])
    }

    @Test func aRejectedValueIsReportedAndChangesNothing() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        var group = try fixture.group()
        group.controls[0].field = "missing"
        fixture.tweaks.commit("5", control: group.controls[0], in: group)
        #expect(fixture.tweaks.problem != nil)
        #expect(fixture.undoCount == 0)
        #expect(!fixture.document.isDirty)
    }

    @Test func savingANewGroupMarksTheTabAndRemovingItKeepsTheScene() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        var group = try fixture.group()
        group.title = "More torches"
        let content = fixture.document.content
        try fixture.tweaks.save(group, name: "more")
        #expect(fixture.tweaks.files.map(\.name) == ["more", "torches"])
        #expect(fixture.tweaks.hasUnseenGroups)
        fixture.tweaks.isVisible = true
        #expect(!fixture.tweaks.hasUnseenGroups)
        try fixture.tweaks.save(group, name: "third")
        #expect(!fixture.tweaks.hasUnseenGroups)
        fixture.tweaks.remove(name: "more")
        #expect(fixture.tweaks.files.map(\.name) == ["third", "torches"])
        #expect(fixture.document.content == content)
    }

    @Test func cancellingADragRestoresTheScene() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = try fixture.group()
        let original = fixture.document.content
        fixture.tweaks.preview("5", control: group.controls[0], in: group)
        #expect(fixture.value("intensity") == 5)
        fixture.tweaks.cancelInteraction()
        #expect(fixture.document.content == original)
        #expect(!fixture.document.isDirty)
        #expect(fixture.undoCount == 0)
    }

    @Test func selectingTargetsStepsThroughThem() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = try fixture.group()
        var lights = group.controls[0]
        lights.targets = .init(all: true)
        var selected: [String?] = []
        for _ in 0..<3 {
            fixture.tweaks.selectNextTarget(of: lights, in: group)
            selected.append(fixture.document.sceneModel?.editor?.selectedEntity)
        }
        #expect(selected == ["torch", "lamp", "torch"])
        #expect(fixture.undoCount == 0)
    }

    @Test func selectingObjectsKeepsTheTweaksTabOpen() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let editor = EditorViewModel(project: EditorProjectReference(name: "Cave", path: fixture.root.path))
        defer { editor.stopProjectFileWatching() }
        editor.toolStrip.activeRightTool = "tweaks"
        editor.presentSceneInspectorForSelection()
        #expect(editor.toolStrip.activeRightTool == "tweaks")
        editor.presentSceneInspector()
        #expect(editor.toolStrip.activeRightTool == "inspector")
    }

    @Test func aDragWithoutAStepLandsOnShortNumbers() {
        #expect(EditorTweakSliderView.rounded(16.833332, span: 32) == 16.8)
        #expect(EditorTweakSliderView.rounded(0.123456, span: 1) == 0.123)
        #expect(EditorTweakSliderView.rounded(1234.5, span: 10_000) == 1230)
    }

    @Test func autosaveDuringADragKeepsItOneStep() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let reference = EditorProjectReference(name: "Cave", path: fixture.root.path)
        let editor = EditorViewModel(project: reference, autosaveDelay: .milliseconds(20))
        defer { editor.stopProjectFileWatching() }
        editor.workbench.open(.scene(fixture.document))
        let group = try fixture.group()
        func intensity() -> Double? {
            editor.workbench.activeSceneDocument?.sceneModel?.entities.first { $0.id == "torch" }?.components[Self.light]?["intensity"]?.doubleValue
        }
        editor.tweaks.commit("3", control: group.controls[0], in: group)
        editor.tweaks.preview("4", control: group.controls[0], in: group)
        try await Task.sleep(for: .milliseconds(200))
        editor.tweaks.preview("5", control: group.controls[0], in: group)
        try await Task.sleep(for: .milliseconds(200))
        editor.tweaks.commit("6", control: group.controls[0], in: group)
        #expect(editor.workbench.performDocumentHistory(redo: false))
        #expect(intensity() == 3)
        try await Task.sleep(for: .milliseconds(200))
        #expect(editor.workbench.activeSceneDocument?.isDirty == false)
    }

    @Test func aFieldCanTellItsOwnDragFromAnOutsideChange() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = try fixture.group()
        let control = group.controls[0]
        fixture.tweaks.preview("4", control: control, in: group)
        #expect(fixture.tweaks.committedValue(of: control, in: group) == "2")
        fixture.tweaks.commit("4", control: control, in: group)
        #expect(fixture.tweaks.committedValue(of: control, in: group) == "4")
        #expect(fixture.workbench.performDocumentHistory(redo: false))
        #expect(fixture.tweaks.committedValue(of: control, in: group) == "2")
    }

    @Test func removingABrokenControlKeepsTheRest() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        fixture.tweaks.removeControl("reach", name: "torches")
        #expect(fixture.tweaks.files.first?.group?.controls.map(\.id) == ["brightness", "cooldown", "color"])
        for id in ["brightness", "cooldown", "color"] {
            fixture.tweaks.removeControl(id, name: "torches")
        }
        #expect(fixture.tweaks.files.isEmpty)
    }

    @Test func changedTweakFilesAreReadAgain() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try EditorTweakStore(projectURL: fixture.root).save(try fixture.group(), name: "lamps")
        fixture.tweaks.projectFilesDidChange(["Assets/Slide.ada"])
        #expect(fixture.tweaks.files.map(\.name) == ["torches"])
        fixture.tweaks.projectFilesDidChange(["Tweaks/lamps.tweak"])
        #expect(fixture.tweaks.files.map(\.name) == ["lamps", "torches"])
    }

    @Test func aMissingSceneIsToldFromAClosedOne() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        var group = try fixture.group()
        #expect(!fixture.tweaks.isSceneMissing(group))
        group.scene = "Assets/Scenes/Gone.ascn"
        #expect(fixture.tweaks.isSceneMissing(group))
    }

    @Test func homeAndEndJumpToTheEndsOfTheRange() {
        let slider = EditorTweakSliderView(frame: .zero)
        slider.range = 1...32
        slider.value = 2
        var written: [Double] = []
        slider.onEnd = { written.append($0) }
        for key in [KeyCode.home, .end] {
            slider.onKeyEvent(KeyEvent(window: .empty, keyCode: key, modifiers: [], status: .down, time: 0, isRepeated: false))
        }
        #expect(written == [1, 32])
    }

    @Test func onlyControlsWithTheSameObjectsShareOneSummary() {
        func binding(_ targets: [String]) -> EditorTweakBinding {
            EditorTweakBinding(targets: targets, typeName: "light", state: .ready("1"))
        }
        #expect(EditorTweakGroupView.sharesTargets([binding(["a"]), binding(["a"])]))
        #expect(!EditorTweakGroupView.sharesTargets([binding(["a"]), binding(["b"])]))
    }

    @Test func anUnchangedPickerColourIsNotWritten() {
        let seed = EditorInspectorColorValue(red: 1, green: 1, blue: 1, alpha: 1)
        #expect(EditorTweakColorField.pickedValue(seed, seed: seed) == nil)
        #expect(EditorTweakColorField.pickedValue(EditorInspectorColorValue(red: 1, green: 0, blue: 0, alpha: 1), seed: seed) == "1, 0, 0")
        // The system dialog answers in 8-bit steps, so an untouched colour comes back slightly different.
        let exact = EditorInspectorColorValue(red: 0.5, green: 0.25, blue: 0.1, alpha: 1)
        let rounded = EditorInspectorColorValue(red: 128 / 255, green: 64 / 255, blue: 26 / 255, alpha: 1)
        #expect(EditorTweakColorField.pickedValue(rounded, seed: exact) == nil)
    }

    @Test func aViewportEditDuringADragKeepsTheSceneFormat() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = try fixture.group()
        fixture.tweaks.preview("4", control: group.controls[0], in: group)
        // The viewport encodes from the content it has cached, which during a drag is the preview.
        var edited = fixture.document
        var model = try #require(edited.sceneModel)
        model.entities[1].name = "Moved lamp"
        edited.content = try #require(String(bytes: try JSONEncoder().encode(model), encoding: .utf8))
        edited.sceneModel = model
        fixture.workbench.replaceSceneDocument(edited)
        #expect(!fixture.document.content.hasPrefix("{"))
        #expect(fixture.document.sceneModel?.entities[1].name == "Moved lamp")
        #expect(fixture.value("intensity") == 4)
    }

    @Test func aSceneWithANonFiniteNumberCanStillBeDragged() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        var edited = fixture.document
        var model = try #require(edited.sceneModel)
        model.entities[1].components[Self.light]?["range"] = .double(.infinity)
        edited.content = try model.encodedYAML()
        edited.sceneModel = model
        fixture.workbench.replaceSceneDocument(edited)
        let group = try fixture.group()
        fixture.tweaks.preview("4", control: group.controls[0], in: group)
        #expect(fixture.tweaks.problem == nil)
        #expect(fixture.value("intensity") == 4)
    }

    @Test func savingAnotherSceneDoesNotEndTheDrag() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let group = try fixture.group()
        fixture.tweaks.preview("4", control: group.controls[0], in: group)
        fixture.workbench.saveSceneDocument(id: "scene:Assets/Scenes/Other.ascn")
        // A save that is blocked records its message on that scene; it does not touch this drag either.
        fixture.workbench.updateSceneDocument(id: "scene:Assets/Scenes/Other.ascn") { $0.statusMessage = "Save failed" }
        #expect(fixture.workbench.scenePreview != nil)
        fixture.tweaks.cancelInteraction()
        #expect(fixture.value("intensity") == 2)
    }

    @Test func theSidebarAsksTheAgentAndConfirmsRemoval() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        var drafts: [String] = []
        let sidebar = EditorTweaksSidebar(model: fixture.tweaks, isPlaying: false, onAskAgent: { drafts.append($0) }, onOpenScene: { _ in })
        let container = UIContainerView(rootView: sidebar.theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 320, height: 900)
        container.layoutSubviews()
        func tap(_ identifier: String) throws {
            _ = try container.uiTapNode(matching: .accessibilityIdentifier(identifier))
            container.layoutSubviews()
        }
        try tap("AdaEditor.Tweaks.Ask")
        #expect(drafts.count == 1)
        try tap("AdaEditor.Tweaks.torches.Actions")
        try tap("AdaEditor.Tweaks.torches.Remove")
        #expect(fixture.tweaks.files.map(\.name) == ["torches"])
        try tap("AdaEditor.Tweaks.torches.ConfirmRemove")
        #expect(fixture.tweaks.files.isEmpty)
    }

    @MainActor
    private final class Fixture {
        let root: URL
        let workbench: EditorWorkbenchViewModel
        let tweaks: EditorTweaksViewModel
        private(set) var edits = 0

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("tweaks-panel-\(UUID().uuidString)", isDirectory: true)
            let scenes = root.appendingPathComponent("Assets/Scenes", isDirectory: true)
            try FileManager.default.createDirectory(at: scenes, withIntermediateDirectories: true)
            let slide: EditorSceneValue = .object(["type": .string("game.slide"), "version": .int(1), "payload": .object(["cooldown": .double(3)])])
            let model = EditorSceneModel(
                scene: .init(id: "cave", name: "Cave"),
                entities: [
                    EditorSceneEntity(
                        id: "torch",
                        name: "Torch",
                        enabled: true,
                        components: [light: ["intensity": .double(2), "radiance": .array([.double(4), .double(2), .double(0)])]]
                    ),
                    EditorSceneEntity(id: "lamp", name: "Lamp", enabled: true, components: [light: ["intensity": .double(2)]]),
                    EditorSceneEntity(
                        id: "player",
                        name: "Player",
                        enabled: true,
                        components: [EditorBuiltInComponentType.scriptableComponents: ["scripts": .array([slide])]]
                    ),
                ]
            )
            let content = try model.encodedYAML()
            let url = scenes.appendingPathComponent("Cave.ascn")
            try content.write(to: url, atomically: true, encoding: .utf8)
            let document = EditorSceneDocument(
                id: documentID,
                title: "Cave.ascn",
                relativePath: path,
                absolutePath: url.path,
                content: content,
                lastSavedContent: content,
                sceneModel: model,
                isDirty: false,
                loadSummary: .init(entityCount: model.entities.count, warnings: [])
            )
            workbench = EditorWorkbenchViewModel(openDocuments: [.scene(document)], activeDocumentID: documentID)
            let script = EditorScriptableObjectDescriptor(
                fields: [.init(name: "cooldown", defaultValue: .double(1), kind: .float)],
                identifier: "game.slide",
                name: "SlideController",
                requiredComponentTypeNames: [],
                sourcePath: "Assets/Slide.ada",
                version: 1
            )
            tweaks = EditorTweaksViewModel(workbench: workbench, projectURL: root) { [script] }
            try EditorTweakStore(projectURL: root).save(Self.torches, name: "torches")
            tweaks.reload()
            workbench.setDocumentEditedHandler { [weak self] _ in self?.edits += 1 }
        }

        private static var torches: EditorTweakGroup {
            func number(_ id: String, _ field: String) -> EditorTweakControl {
                EditorTweakControl(id: id, label: id, kind: .number, min: 0, max: 32, targets: .init(name: "Torch"), component: light, field: field)
            }
            var cooldown = number("cooldown", "cooldown")
            (cooldown.component, cooldown.script, cooldown.targets) = (nil, "SlideController", .init(all: true))
            var color = number("color", "radiance")
            (color.kind, color.min, color.max) = (.color, nil, nil)
            return EditorTweakGroup(title: "Torches", scene: path, controls: [number("brightness", "intensity"), number("reach", "range"), cooldown, color])
        }

        var document: EditorSceneDocument {
            guard let document = workbench.activeSceneDocument else {
                fatalError("The fixture scene is closed")
            }
            return document
        }

        var undoCount: Int { workbench.sceneUndoHistory[documentID]?.count ?? 0 }

        func group() throws -> EditorTweakGroup {
            try #require(tweaks.files.first { $0.name == "torches" }?.group)
        }

        func payload() -> EditorComponentPayload {
            document.sceneModel?.entities.first { $0.id == "torch" }?.components[light] ?? [:]
        }

        func value(_ field: String) -> Double? {
            payload()[field]?.doubleValue
        }

        func cooldown() -> Double? {
            let scripts = document.sceneModel?.entities.first { $0.id == "player" }?.components[EditorBuiltInComponentType.scriptableComponents]?["scripts"]
            guard case let .array(values)? = scripts, case let .object(script) = values[0], case let .object(payload)? = script["payload"] else {
                return nil
            }
            return payload["cooldown"]?.doubleValue
        }

        func remove() {
            try? FileManager.default.removeItem(at: root)
        }
    }
}
