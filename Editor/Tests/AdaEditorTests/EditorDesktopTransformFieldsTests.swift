#if os(macOS) || os(Windows) || os(Linux)
    @_spi(AdaEngine) import AdaEngine
    import Foundation
    import Math
    import Testing

    @testable import AdaEditor

    @MainActor
    @Suite(.serialized)
    struct EditorDesktopTransformFieldsTests {
        init() {
            if unsafe RenderEngine.shared == nil {
                unsafe RenderEngine.configurations.preferredBackend = .headless
                RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "DesktopTransformFields")))
            }
        }

        @Test
        func transformAxesReflowWithoutLosingAnActiveEdit() async throws {
            var scene = EditorSceneModel.default(projectName: "Desktop Inspector")
            let entityID = try #require(scene.rootEntityID)
            let inspector = EditorInspectorSidebarViewModel()
            let viewport = EditorSceneViewportModel()
            defer { viewport.disconnect() }
            viewport.configure(
                sceneContent: try scene.encodedYAML(),
                onSelectionChanged: { inspector.selectEntity($0) },
                onDocumentContentChanged: { _ in }
            )
            var commits = 0
            inspector.updateComponentField = { type, field, value in
                commits += 1
                scene.updateField(typeName: type, field: field, value: value, in: entityID)
            }
            let container = UIContainerView(rootView: EditorInspectorSidebar(viewModel: inspector))

            func resize(_ width: Float) async {
                container.frame = Rect(x: 0, y: 0, width: width, height: 620)
                container.bounds.size = container.frame.size
                for _ in 0..<4 {
                    await Task.yield()
                    container.layoutIfNeeded()
                    container.update(1 / 60)
                }
            }

            func axis(_ field: String, _ letter: String) -> UINodeSelector {
                .accessibilityIdentifier("AdaEditor.Inspector.Axis.\(EditorBuiltInComponentType.transform).\(field).\(letter)")
            }

            await resize(420)
            let wideX = try container.uiNode(matching: axis("rotation", "X"))
            let wideW = try container.uiNode(matching: axis("rotation", "W"))
            #expect(wideX.absoluteFrame.minY == wideW.absoluteFrame.minY)
            let positionX = axis("position", "X")
            _ = try container.uiTapNode(matching: positionX)
            #expect(container.uiPerformTextEditingCommand(.selectAll))
            container.onTextInputEvent(.init(window: .empty, text: "-12.5", action: .insert, time: 0))
            let focusedAxis = try container.uiLayoutDiagnostics(matching: nil, subtreeDepth: nil).focusedNode?.runtimeId
            try #require(focusedAxis != nil)
            #expect(commits == 0)

            await resize(300)
            let mediumX = try container.uiNode(matching: axis("rotation", "X"))
            let mediumZ = try container.uiNode(matching: axis("rotation", "Z"))
            #expect(mediumZ.absoluteFrame.minY > mediumX.absoluteFrame.minY, "Rotation wraps at the standard Inspector width")
            #expect(mediumX.absoluteFrame.minX == mediumZ.absoluteFrame.minX)
            await resize(220)
            let narrowX = try container.uiNode(matching: positionX)
            let narrowZ = try container.uiNode(matching: axis("position", "Z"))
            #expect(narrowZ.absoluteFrame.minY > narrowX.absoluteFrame.minY, "Position wraps at the minimum Inspector width")
            #expect(narrowZ.absoluteFrame.minX == narrowX.absoluteFrame.minX)
            #expect(narrowZ.absoluteFrame.maxX <= 220)
            #expect(try container.uiLayoutDiagnostics(matching: nil, subtreeDepth: nil).focusedNode?.runtimeId == focusedAxis)
            #expect(commits == 0)

            container.onKeyEvent(.init(window: .empty, keyCode: .enter, modifiers: [], status: .down, time: 0, isRepeated: false))
            let transform = try #require(scene.entities.first?.components[EditorBuiltInComponentType.transform])
            let position = try #require(transform["position"])
            #expect(position == .array([.double(-12.5), .double(0), .double(0)]))
            #expect(commits == 1)
        }

        @Test
        func liveTransformAxesArePresentAndReadOnly() throws {
            let world = World(name: "Live transform Inspector")
            let root = world.spawn("Root") { Transform(position: Vector3(-12.5, 0.707, 3)) }
            let play = EditorPlayInspectionModel()
            play.attach(world)
            play.select(root.id)
            let snapshot = try #require(play.selection)
            let inspector = EditorInspectorSidebarViewModel()
            inspector.runtimeSelection = snapshot

            let container = UIContainerView(rootView: EditorInspectorSidebar(viewModel: inspector))
            container.frame = Rect(x: 0, y: 0, width: 300, height: 600)
            container.bounds.size = container.frame.size
            container.layoutIfNeeded()
            let x = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Inspector.LiveTransform.position.X"))
            let w = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Inspector.LiveTransform.rotation.W"))
            #expect(!x.canBecomeFocused)
            #expect(!w.canBecomeFocused)
        }

        @Test
        func invalidInputReservesRoomBeforeTheNextAxisRow() async throws {
            let scene = EditorSceneModel.default(projectName: "Desktop Inspector")
            let inspector = EditorInspectorSidebarViewModel()
            let viewport = EditorSceneViewportModel()
            defer { viewport.disconnect() }
            viewport.configure(
                sceneContent: try scene.encodedYAML(),
                onSelectionChanged: { inspector.selectEntity($0) },
                onDocumentContentChanged: { _ in }
            )
            inspector.updateComponentField = { _, _, _ in Issue.record("Invalid input was committed") }
            let container = UIContainerView(rootView: EditorInspectorSidebar(viewModel: inspector))
            container.frame = Rect(x: 0, y: 0, width: 220, height: 620)
            container.bounds.size = container.frame.size
            container.layoutIfNeeded()

            let prefix = "AdaEditor.Inspector.Axis.\(EditorBuiltInComponentType.transform).position"
            let nextRow = UINodeSelector.accessibilityIdentifier(prefix + ".Z")
            let before = try container.uiNode(matching: nextRow).absoluteFrame.minY
            _ = try container.uiTapNode(matching: .accessibilityIdentifier(prefix + ".X"))
            #expect(container.uiPerformTextEditingCommand(.selectAll))
            container.onTextInputEvent(.init(window: .empty, text: "-", action: .insert, time: 0))
            container.onKeyEvent(.init(window: .empty, keyCode: .enter, modifiers: [], status: .down, time: 0, isRepeated: false))
            for _ in 0..<4 {
                await Task.yield()
                container.update(1 / 60)
                container.layoutIfNeeded()
            }
            let after = try container.uiNode(matching: nextRow).absoluteFrame.minY
            #expect(after > before + 8, "An inline validation error reserves space before the next axis row")
        }

        @Test
        func nonfiniteLiveValuesSurvivePlayerTransport() throws {
            let world = World(name: "Nonfinite live Transform")
            let root = world.spawn("Root") { Transform(position: Vector3(.nan, .infinity, -.infinity)) }
            let play = EditorPlayInspectionModel()
            play.attach(world)
            play.select(root.id)
            let original = try #require(play.selection)
            let data = try JSONEncoder().encode(original)
            let snapshot = try JSONDecoder().decode(EditorPlayInspectionModel.Snapshot.self, from: data)
            #expect(snapshot == original)
        }
    }
#endif

#if (os(macOS) && canImport(SAGAMetal)) || os(Windows)
    @MainActor
    @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["ADA_TRANSFORM_FIELD_SNAPSHOTS"] != nil))
    struct EditorDesktopTransformFieldSnapshotTests {
        @Test
        func inspectorWidthsAndReadOnlyState() async throws {
            let path = try #require(ProcessInfo.processInfo.environment["ADA_TRANSFORM_FIELD_SNAPSHOTS"])
            let output = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let renderer = try EditorUISnapshotRenderer()
            var scene = EditorSceneModel.default(projectName: "Desktop Inspector")
            let root = try #require(scene.entities.firstIndex { $0.id == scene.rootEntityID })
            scene.entities[root].components[EditorBuiltInComponentType.transform]?["position"] = .array([
                .double(-12.5), .double(0.707), .double(0),
            ])
            let inspector = EditorInspectorSidebarViewModel()
            let viewport = EditorSceneViewportModel()
            defer { viewport.disconnect() }
            viewport.configure(
                sceneContent: try scene.encodedYAML(),
                onSelectionChanged: { inspector.selectEntity($0) },
                onDocumentContentChanged: { _ in }
            )
            let container = UIContainerView(rootView: EditorInspectorSidebar(viewModel: inspector).theme(.adaEditor))

            func capture(_ width: Float, name: String, edit: Bool = false) async throws {
                container.frame = Rect(x: 0, y: 0, width: width, height: 525)
                container.bounds.size = container.frame.size
                container.layoutIfNeeded()
                if edit {
                    let axis = "AdaEditor.Inspector.Axis.\(EditorBuiltInComponentType.transform).position.X"
                    _ = try container.uiTapNode(matching: .accessibilityIdentifier(axis))
                }
                for _ in 0..<4 {
                    await Task.yield()
                    container.update(1 / 60)
                    container.layoutIfNeeded()
                }
                let image = try await renderer.render(container)
                try image.writePNG(to: output.appendingPathComponent(name + ".png"))
            }

            try await capture(420, name: "inspector-420")
            try await capture(220, name: "inspector-220")
            try await capture(300, name: "inspector-300-focused", edit: true)
            #expect(container.uiPerformTextEditingCommand(.selectAll))
            container.onTextInputEvent(.init(window: .empty, text: "-", action: .insert, time: 0))
            container.onKeyEvent(.init(window: .empty, keyCode: .enter, modifiers: [], status: .down, time: 0, isRepeated: false))
            try await capture(220, name: "inspector-220-invalid")

            let world = World(name: "Read-only Transform")
            let entity = world.spawn("Root") { Transform(position: Vector3(-12.5, 0.707, 3)) }
            let play = EditorPlayInspectionModel()
            play.attach(world)
            play.select(entity.id)
            let snapshot = try #require(play.selection)
            inspector.runtimeSelection = snapshot
            try await capture(300, name: "inspector-300-live")
        }
    }
#endif
