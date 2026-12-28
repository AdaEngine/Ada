@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Testing

@testable import AdaEditor

@MainActor
@Suite(.serialized) struct EditorAuthoringDockTests {
    @Test func toolsHasItsOwnRailEntryAndShaderLeavesBuildOutput() throws {
        let items = AdaEngineStyleContent.leftBottomSidebarTools
        let build = try #require(items.firstIndex { $0.identifier == "build" })
        #expect(items.dropFirst(build + 1).first?.identifier == "tools")
        #expect(!AdaEngineStyleContent.outputTabs.contains("Shader Editor"))
    }

    @Test func zoomAndScrubKeepSelectionAndTime() {
        let state = EditorCinematicViewModel()
        let sequence = EditorCinematicSequence(name: "Drive", duration: 60)
        state.selectedKey = "lens"
        state.scrub(documentID: "scene", sequence: sequence, time: 26)
        state.zoom(1 / 6, duration: 60)
        #expect(state.window(60) == 21...31)
        state.scrub(documentID: "scene", sequence: sequence, time: 59)
        #expect(state.window(60) == 50...60)
        state.stop()
        #expect(state.preview == nil)
        #expect(state.selectedKey == "lens")
        #expect(state.time == 59)
        state.zoom(10, duration: 60)
        #expect(state.window(60) == 0...60)
    }

    @Test func missingModelDoesNotReassignBrush() {
        let state = EditorTerrainEditingState()
        state.isEnabled = true
        state.lastTarget = "terrain"
        state.dockTab = "Mesh Instancing"
        state.sourcePrototypeID = 5
        #expect(!state.usesBrush)
        state.sourceManifest = TerrainManifestAsset(spacing: 1, originX: 0, originZ: 0, meshPrototypes: [.init(id: 3, assetPath: "rock.glb")])
        #expect(!state.usesBrush)
        #expect(state.sourcePrototypeID == 5)
        state.sourcePrototypeID = 3
        #expect(state.usesBrush)
        state.dockTab = "Height Generator"
        #expect(!state.usesBrush)
    }

    @Test func joiningCannotLeaveBrushArmedOnCamera() {
        let viewport = EditorSceneViewportModel()
        var scene = EditorSceneModel.default(projectName: "Blank")
        let camera = scene.addEntity(name: "Camera", parentID: nil).id
        viewport.sceneModel = scene
        viewport.createTerrain()
        viewport.editSelectedTerrain()
        viewport.terrainEditing.dockTab = "Joining"
        viewport.selectedEditorID = camera
        viewport.terrainEditing.dockTab = "Sculpt"
        #expect(!viewport.handleTerrainPointer(at: .zero, began: true))
    }

    @Test func emptyCameraNeverBorrowsAnotherTrack() {
        var scene = EditorSceneModel.default(projectName: "Blank")
        let camera = scene.addEntity(name: "New camera", parentID: nil).id
        scene.addComponent(typeName: EditorBuiltInComponentType.camera, to: camera)
        scene.editor?.selectedEntity = camera
        var sequence = EditorCinematicSequence(name: "Drive", duration: 60)
        sequence.poses = [.init(camera: "another", time: 0, position: .zero, rotation: .identity)]
        #expect(sequence.trackPoses(in: scene).isEmpty)
        #expect(sequence.trackPoses(in: nil).count == 1)
    }

    @Test func missingFollowCanBeRemovedWithoutLosingLocalKeys() throws {
        var sequence = EditorCinematicSequence(name: "Drive", duration: 60)
        sequence.poses = [.init(camera: "lens", time: 0, position: [1, 2, 3], rotation: .identity)]
        sequence.follows = ["lens": .init(target: "deleted")]
        try sequence.rebind("lens", parent: nil, to: nil, matrix: { _ in nil })
        #expect(sequence.follows == nil)
        #expect(sequence.poses.first?.position == [1, 2, 3])
    }

    @Test func hoverCannotMoveReleasedStroke() {
        let viewport = EditorSceneViewportModel()
        viewport.setTerrainEditing(true)
        let brush = viewport.terrainEditing
        brush.isSourceBusy = true
        brush.pointer = .zero
        brush.sourceReleaseRequested = true
        _ = viewport.handleTerrainPointer(at: .init(x: 200, y: 120))
        #expect(brush.pointer == .zero)
    }

    @Test func pendingHitUsesTheModelAndToolFromPointerDown() {
        let viewport = EditorSceneViewportModel()
        let brush = viewport.terrainEditing
        brush.sourceTool = .scatter
        brush.sourcePrototypeID = 5
        brush.radius = 2
        brush.fixedSpin = 90
        brush.randomSpin = 45
        brush.heightOffset = -0.25
        brush.alignToNormal = false
        let hit = viewport.terrainCommandAtPointerDown()
        brush.fixedSpin = 0
        brush.randomSpin = 360
        brush.heightOffset = 0
        brush.alignToNormal = true
        brush.sourceTool = .eraseMeshes
        brush.sourcePrototypeID = 7
        brush.radius = 9
        guard case let .instances(stroke) = hit([3, 4, 5]) else {
            Issue.record("The pending stroke changed kind")
            return
        }
        #expect(stroke.settings.prototypeID == 5)
        #expect(stroke.settings.operation == .paint)
        #expect(stroke.settings.radius == 2)
        #expect(abs(stroke.settings.yawRange.lowerBound - .pi / 2) < 0.0001)
        #expect(abs(stroke.settings.yawRange.upperBound - .pi * 0.75) < 0.0001)
        #expect(stroke.settings.heightOffset == -0.25)
        #expect(!stroke.settings.alignToNormal)
        #expect(stroke.points.first?.position == [3, 4, 5])
    }

    @Test func scenePaletteKeepsAuthoredLevelNumbers() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "Scene models")))
        }
        let viewport = EditorSceneViewportModel()
        var scene = EditorSceneModel.default(projectName: "Blank")
        let owner = scene.addEntity(name: "Cliff", parentID: nil)
        let index = try #require(scene.entities.firstIndex { $0.id == owner.id })
        scene.entities[index].components[EditorBuiltInComponentType.model3DSource] = [
            "source": .string("@res://cliff.glb"),
            "lod": .object(["sources": .array([.string("@res://far.gltf"), .string("@res://tiny.glb")])])
        ]
        viewport.sceneModel = scene
        let state = viewport.terrainEditing
        state.isEnabled = true
        state.dockTab = "Mesh Instancing"
        state.sourceTool = .scatter
        let panel = EditorTerrainDockPanel(state: state, onChange: {}, viewport: viewport, finish: {})
        let container = UIContainerView(rootView: panel.theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 1200, height: 260)
        container.bounds.size = container.frame.size
        for step in 0..<3 {
            for _ in 0..<5 {
                await Task.yield()
                container.update(1 / 60)
                container.layoutIfNeeded()
            }
            if step == 0 { _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.From Scene")) }
            if step == 1 { _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.LOD.2")) }
        }
        #expect(container.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Terrain.LOD.1")).isEmpty)
        #expect(!container.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Terrain.LOD.0")).isEmpty)
        let path = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.ScenePath"))
        #expect(path.accessibilityLabel == "@res://tiny.glb")
        #expect(state.sourceManifest == nil)
        #expect(viewport.selectedEditorID == nil)
    }

    @Test func texturesShareTheMeshPalette() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "TexturePalette")))
        }
        let state = EditorTerrainEditingState()
        state.isEnabled = true
        state.dockTab = "Materials"
        state.sourceTool = .paint
        let viewport = EditorSceneViewportModel()
        let panel = EditorTerrainDockPanel(state: state, onChange: {}, viewport: viewport, finish: {})
        let container = UIContainerView(rootView: panel.theme(.adaEditor))
        func layout(_ width: Float) async {
            container.frame = Rect(x: 0, y: 0, width: width, height: 240)
            container.bounds.size = container.frame.size
            for _ in 0..<6 {
                await Task.yield()
                container.update(1 / 60)
                container.layoutIfNeeded()
            }
        }
        let previousLanguage = EditorLocalization.shared.preference
        defer { EditorLocalization.shared.preference = previousLanguage }
        await layout(1100)
        #expect(!container.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Terrain.EmptyMaterials")).isEmpty)
        state.lastTarget = "valley"
        #expect(!state.usesBrush)
        let palette = TerrainMaterialPalette(layers: [
            .init(id: 3, name: "Brick"), .init(id: 9, name: "Slate", albedoPath: "rock/slate.png")
        ], fallbackLayerID: 3)
        state.sourceManifest = TerrainManifestAsset(spacing: 1, originX: 0, originZ: 0, materials: palette)
        #expect(!state.usesBrush)
        state.sourceLayerID = 3
        #expect(state.usesBrush)
        for width: Float in [398, 536, 810, 1100, 2000] {
            EditorLocalization.shared.preference = width < 1000 ? .russian : .english
            await layout(width)
            let card = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.Material.9"))
            let brush = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.Strength"))
            let add = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.AddMaterial"))
            #expect(brush.absoluteFrame.maxY <= card.absoluteFrame.minY)
            #expect(add.absoluteFrame.maxX <= width)
            #expect(card.absoluteFrame.maxX <= width)
            #expect(card.absoluteFrame.maxY <= 240)
        }
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.Material.9"))
        #expect(state.sourceLayerID == 9)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.EraseMaterial"))
        #expect(state.sourceTool == .erasePaint)
        await layout(2000)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.PaintMaterial"))
        #expect(state.sourceTool == .paint)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.Palette.Meshes"))
        await layout(2000)
        #expect(state.dockTab == "Mesh Instancing")
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.Palette.Textures"))
        await layout(2000)
        #expect(state.dockTab == "Materials")
        #expect(state.sourceLayerID == 9)
        #expect(state.sourceTool == .paint)
    }

    @Test func mountedPaletteUsesResourceIDs() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "Palette")))
        }
        let state = EditorTerrainEditingState()
        state.isEnabled = true
        state.dockTab = "Mesh Instancing"
        state.sourceTool = .scatter
        state.sourceManifest = TerrainManifestAsset(spacing: 1, originX: 0, originZ: 0, meshPrototypes: [
            .init(id: 1, assetPath: "first/prop.glb"), .init(id: 2, assetPath: "second/prop.vox")
        ])
        let viewport = EditorSceneViewportModel()
        let panel = EditorTerrainDockPanel(state: state, onChange: {}, viewport: viewport, finish: {})
        let container = UIContainerView(rootView: panel.theme(.adaEditor))
        let previousLanguage = EditorLocalization.shared.preference
        defer { EditorLocalization.shared.preference = previousLanguage }
        for width: Float in [398, 536, 750, 1092, 2000] {
            EditorLocalization.shared.preference = width == 398 || width == 750 || width == 2000 ? .russian : .english
            container.frame = Rect(x: 0, y: 0, width: width, height: 240)
            container.bounds.size = container.frame.size
            for _ in 0..<6 {
                await Task.yield()
                container.update(1 / 60)
                container.layoutIfNeeded()
            }
            let card = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.Model.2"))
            #expect(card.absoluteFrame.size.width >= 64)
            #expect(card.absoluteFrame.maxY <= 240)
            _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.Model.2"))
            #expect(state.sourcePrototypeID == 2)
            let density = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.Density"))
            let spacing = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.Spacing"))
            #expect(spacing.absoluteFrame.maxX <= width)
            #expect(density.absoluteFrame.maxX <= width)
            #expect(density.absoluteFrame.maxY <= card.absoluteFrame.minY)
            if width == 2000 {
                let rotation = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.Rotation"))
                #expect(rotation.absoluteFrame.maxY <= 240)
                let radius = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.Radius"))
                #expect(radius.absoluteFrame.maxX <= density.absoluteFrame.minX)
                #expect(radius.absoluteFrame.minY == density.absoluteFrame.minY)
                _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.Placement"))
                for _ in 0..<4 {
                    await Task.yield()
                    container.update(1 / 60)
                    container.layoutIfNeeded()
                }
                let slope = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.Slope"))
                #expect(slope.absoluteFrame.maxX <= width)
                #expect(slope.absoluteFrame.maxY <= 240)
                #expect(state.sourcePrototypeID == 2)
                for action in ["CloseSettings", "Quick.Material", "Quick.Mesh"] {
                    _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Terrain.\(action)"))
                    for _ in 0..<4 {
                        await Task.yield()
                        container.update(1 / 60)
                        container.layoutIfNeeded()
                    }
                    if action == "Quick.Material" { #expect(state.dockTab == "Materials") }
                }
                #expect(state.dockTab == "Mesh Instancing")
                #expect(state.sourcePrototypeID == 2)
            }
        }
    }
}
