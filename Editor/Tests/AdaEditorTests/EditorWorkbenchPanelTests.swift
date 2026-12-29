@testable import AdaEditor
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) @testable import AdaUI
import Foundation
import Testing

@MainActor @Suite(.serialized)
struct EditorWorkbenchPanelTests {
    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World()))
        }
    }

    @Test func performanceMenuIconsKeepTheirFont() {
        let root = UIContainerView(rootView: EditorPerformancePanel(model: EditorPerformanceModel()).theme(.adaEditor))
        root.frame = Rect(x: 0, y: 0, width: 1000, height: 350)
        root.bounds.size = root.frame.size
        root.layoutIfNeeded()
        let context = UIGraphicsContext()
        root.viewTree.rootNode.draw(with: context)
        let fonts = context.getDrawCommands().flatMap { command -> [Font] in
            switch command {
            case let .drawGlyph(glyph, _, _): return [glyph.attributes.font]
            case let .drawText(layout, _, _): return layout.textLines.flatMap { $0.flatMap { $0.map { $0.attributes.font } } }
            default: return []
            }
        }
        #expect(fonts.filter { $0 == AdaEditorMaterialSymbolFont.font(size: 16) }.count >= 3)
    }

    @Test func terminalRendersUnicodeAndSelection() throws {
        let session = EditorTerminalSession()
        session.terminal.feed(text: "\u{1b}[31mHello\u{1b}[0m Привет")
        let view = EditorTerminalView(frame: Rect(x: 17, y: 29, width: 680, height: 200))
        view.session = session
        view.layoutSubviews()
        session.terminal.updateSelection(session.selection, action: 0, column: 0, row: 0)
        session.terminal.updateSelection(session.selection, action: 1, column: 4, row: 0)
        #expect(session.terminal.selectionText(session.selection) == "Hello")
        let context = UIGraphicsContext()
        view.draw(with: context)
        let glyphCommands = context.getDrawCommands().compactMap { command -> (Glyph, Transform3D)? in
            if case let .drawGlyph(glyph, transform, _) = command {
                return (glyph, transform)
            }
            return nil
        }
        #expect(glyphCommands.count == 11)
        for (glyph, transform) in glyphCommands {
            let origin = transform * Vector4(0, 0, 0, 1)
            let bottom = transform * Vector4(glyph.position.x, glyph.position.y, 0, 1)
            let top = transform * Vector4(glyph.position.z, glyph.position.w, 0, 1)
            #expect(origin.x >= 23)
            #expect(origin.y < -29)
            #expect(abs(top.y - bottom.y) < 32)
            #expect(abs(top.x - bottom.x) < 32)
        }
        #expect(view.acceptsKeyboardFocus)
    }

    @Test func terminalFillsWorkspaceAndFollowsResize() async throws {
        let model = EditorViewModel(activeOutputTab: "Terminal")
        model.showLeftPanel = false
        model.showBottomPanel = true
        let root = UIContainerView(rootView: EditorWorkspaceView(
            viewModel: model,
            leftPanel: { Color.clear },
            mainPanel: { Color.clear },
            rightPanel: { Color.clear },
            bottomPanel: { EditorBottomPanel(viewModel: model) }
        ).theme(.adaEditor))
        root.frame.size = Size(width: 1200, height: 700)
        root.bounds.size = root.frame.size
        await settle(root)
        let surface = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.Terminal.Surface")).absoluteFrame
        #expect(surface.width == 1200)
        #expect(surface.height == 180 - 34)
        #expect(surface.maxY == 700)
        #expect(model.terminals.activeSession.terminal.cols == Int((surface.width - 12) / 8.4))
        #expect(model.terminals.activeSession.terminal.rows == Int((surface.height - 8) / 19))

        let handle = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.Workspace.ResizeBottom")).absoluteFrame
        let start = Point(handle.midX, handle.midY)
        for (phase, point) in [(MouseEvent.Phase.began, start), (.changed, start - Point(0, 120)), (.ended, start - Point(0, 120))] {
            root.onMouseEvent(MouseEvent(window: .empty, button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
            await settle(root)
        }
        let expanded = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.Terminal.Surface")).absoluteFrame
        #expect(expanded.height == surface.height + 120)
        #expect(expanded.maxY == 700)
        #expect(model.terminals.activeSession.terminal.rows == Int((expanded.height - 8) / 19))

        root.frame.size = Size(width: 900, height: 600)
        root.bounds.size = root.frame.size
        await settle(root)
        let resized = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.Terminal.Surface")).absoluteFrame
        #expect(resized.width == 900)
        #expect(resized.height == expanded.height)
        #expect(resized.maxY == 600)
        #expect(model.terminals.activeSession.terminal.cols == Int((resized.width - 12) / 8.4))
    }

    @Test func animatorFillsWorkspaceAndFollowsResize() async throws {
        GLTFLoaderResolver.shared.setLoader(NativeGLTFLoader())
        EditorComponentRegistry.registerBuiltIns()
        let engine = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let modelURL = engine.appendingPathComponent("Tests/AdaEngineTests/Fixtures/SkeletalGardenAssets/TwoBoneRibbon.glb")
        var scene = EditorSceneModel.default(projectName: "Animator layout")
        let entity = scene.addEntity(template: .importedModel3D, parentID: scene.rootEntityID)
        let index = try #require(scene.entities.firstIndex { $0.id == entity.id })
        scene.entities[index].components[EditorBuiltInComponentType.model3DSource] = ["source": .string(modelURL.path)]
        scene.selectEntity(entity.id)
        let document = EditorSceneDocument(
            id: "animator-layout",
            title: "Main.ascn",
            relativePath: "Main.ascn",
            absolutePath: modelURL.deletingLastPathComponent().appendingPathComponent("Main.ascn").path,
            content: try scene.encodedYAML(),
            sceneModel: scene,
            isDirty: false,
            loadSummary: .init(entityCount: scene.entities.count, warnings: [])
        )
        let workbench = EditorWorkbenchViewModel(openDocuments: [.scene(document)], activeDocumentID: document.id)
        let model = EditorViewModel(workbench: workbench)
        model.showLeftPanel = false
        model.showBottomPanel = true
        #expect(model.skeletalAnimationTarget != nil)
        let root = UIContainerView(rootView: EditorWorkspaceView(
            viewModel: model,
            leftPanel: { Color.clear },
            mainPanel: { Color.clear },
            rightPanel: { Color.clear },
            bottomPanel: { EditorAnimationPanel(viewModel: model) }
        ).theme(.adaEditor))
        root.frame.size = Size(width: 1200, height: 700)
        root.bounds.size = root.frame.size
        await settle(root)
        for _ in 0..<100 {
            if !root.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.ModelPreview.Viewport")).isEmpty { break }
            try await Task.sleep(for: .milliseconds(10))
            await settle(root)
        }
        let initial = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.Animator.Panel")).absoluteFrame
        #expect(initial.width == 1200)
        #expect(initial.height == 180)
        #expect(initial.maxY == 700)
        let preview = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ModelPreview.Viewport")).absoluteFrame
        #expect(preview.minY >= initial.minY && preview.maxY <= initial.maxY)
        let handle = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.Workspace.ResizeBottom")).absoluteFrame
        let start = Point(handle.midX, handle.midY)
        for (phase, point) in [(MouseEvent.Phase.began, start), (.changed, start - Point(0, 160)), (.ended, start - Point(0, 160))] {
            root.onMouseEvent(MouseEvent(window: .empty, button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
            await settle(root)
        }
        let expanded = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.Animator.Panel")).absoluteFrame
        let expandedPreview = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ModelPreview.Viewport")).absoluteFrame
        #expect(expanded.height == 340)
        #expect(expanded.maxY == 700)
        #expect(expandedPreview.height > preview.height)
        #expect(expandedPreview.minY >= expanded.minY && expandedPreview.maxY <= expanded.maxY)

        root.frame.size = Size(width: 900, height: 600)
        root.bounds.size = root.frame.size
        await settle(root)
        let resized = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.Animator.Panel")).absoluteFrame
        #expect(resized.width == 900)
        #expect(resized.height == expanded.height)
        #expect(resized.maxY == 600)
        _ = try root.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Animator.MorphMode"))
        await settle(root)
        let morph = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.Animator.MorphTargets")).absoluteFrame
        #expect(morph.minY >= resized.minY && morph.maxY <= resized.maxY)
        #expect(morph.maxY == resized.maxY)
    }

    @Test func terminalDefaultsAndInverseTextStayReadable() {
        let session = EditorTerminalSession()
        session.terminal.feed(text: "\u{1b}[0mA\u{1b}[7mB\u{1b}[0m")
        let view = EditorTerminalView(frame: Rect(x: 0, y: 0, width: 680, height: 200))
        view.session = session
        view.layoutSubviews()
        let snapshot = session.terminal.makeRenderSnapshot(scope: .full)
        let fg = snapshot.foregroundColor, bg = snapshot.backgroundColor
        let foreground = Color(red: Float(fg.red) / 65535, green: Float(fg.green) / 65535, blue: Float(fg.blue) / 65535)
        let background = Color(red: Float(bg.red) / 65535, green: Float(bg.green) / 65535, blue: Float(bg.blue) / 65535)
        let context = UIGraphicsContext()
        view.draw(with: context)
        let glyphColors = context.getDrawCommands().compactMap { command -> Color? in
            if case let .drawGlyph(glyph, _, _) = command {
                return glyph.attributes.foregroundColor
            }
            return nil
        }
        let cellColors = context.getDrawCommands().compactMap { command -> Color? in
            if case let .drawQuad(_, _, color) = command {
                return color
            }
            return nil
        }
        #expect(foreground != background)
        #expect(glyphColors == [foreground, background])
        // UIView paints its own backing rectangle before the terminal background and cells.
        #expect(Array(cellColors.dropFirst().prefix(3)) == [background, background, foreground])
    }

    @Test func terminalTabsKeepIndependentBuffersAndUseIcons() async throws {
        let model = EditorViewModel(activeOutputTab: "Terminal")
        let root = UIContainerView(rootView: EditorBottomPanel(viewModel: model)
            .environment(\.metrics, AdaEngineStyleLayoutMetrics(size: Size(width: 1000, height: 350)))
            .theme(.adaEditor))
        root.frame.size = Size(width: 1000, height: 350)
        root.bounds.size = root.frame.size
        await settle(root)
        for tab in ["Problems", "Build", "Tests", "References", "Output", "Performance", "Terminal"] {
            #expect(root.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Output.Tab.\(tab)")).isEmpty)
        }
        let first = model.terminals.activeSession
        first.terminal.feed(text: "FIRST BUFFER")
        _ = try root.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Terminal.New"))
        await settle(root)
        let second = model.terminals.activeSession
        #expect(first !== second)
        #expect(model.terminals.sessions.count == 2)
        second.terminal.feed(text: "SECOND BUFFER")
        _ = try root.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Terminal.Tab.\(first.id)"))
        await settle(root)
        #expect(model.terminals.activeSession === first)
        #expect(String(bytes: first.terminal.getBufferAsData(), encoding: .utf8)?.contains("FIRST BUFFER") == true)
        #expect(String(bytes: first.terminal.getBufferAsData(), encoding: .utf8)?.contains("SECOND BUFFER") == false)
        let context = UIGraphicsContext()
        root.viewTree.rootNode.draw(with: context)
        let fonts = context.getDrawCommands().compactMap { command -> Font? in
            if case let .drawGlyph(glyph, _, _) = command {
                return glyph.attributes.font
            }
            return nil
        }
        #expect(fonts.filter { $0 == AdaEditorMaterialSymbolFont.font(size: 16) }.count >= 8)
        _ = try root.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Terminal.Close.\(first.id)"))
        await settle(root)
        #expect(model.terminals.activeSession === second)
        #expect(model.terminals.sessions.count == 1)
        model.selectOutputTab("Build")
        await settle(root)
        #expect(root.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Output.Tab.Tests")).count == 1)
        model.selectOutputTab("Terminal")
        await settle(root)
        #expect(model.terminals.activeSession === second)
        #expect(String(bytes: second.terminal.getBufferAsData(), encoding: .utf8)?.contains("SECOND BUFFER") == true)
    }

    #if os(macOS) || os(Windows) || os(Linux)
    @Test func problemsAndBuildOutputSupportCopy() async throws {
        let previousClipboard = UIClipboard.getString()
        defer { UIClipboard.setString(previousClipboard ?? "") }
        let model = EditorViewModel(activeOutputTab: "Problems", outputLines: [])
        let root = UIContainerView(rootView: EditorBottomPanel(viewModel: model).theme(.adaEditor))
        root.frame.size = Size(width: 720, height: 190)
        root.bounds.size = root.frame.size
        await settle(root)
        let copyAll = UINodeSelector.accessibilityIdentifier("AdaEditor.Output.CopyAll")
        UIClipboard.setString("keep this")
        if !root.uiFindNodes(matching: copyAll).isEmpty {
            _ = try root.uiTapNode(matching: copyAll)
        }
        #expect(UIClipboard.getString() == "keep this")

        let location = EditorSourceLocation(line: 2, character: 5)
        model.problems = [EditorDiagnostic(
            filePath: "Sources/Game.swift", range: EditorSourceRange(start: location, end: location),
            severity: .error, message: "Не найден игрок", source: "swift"
        )]
        await settle(root)
        func firstSelectableText(in nodes: [UINodeSnapshot]) -> UINodeSnapshot? {
            for node in nodes {
                if node.nodeType.hasSuffix(".TextViewNode") && node.canBecomeFocused { return node }
                if let child = firstSelectableText(in: node.children) { return child }
            }
            return nil
        }
        let problem = try #require(firstSelectableText(in: root.uiTreeRoots()))
        let problemPoint = Point(x: problem.absoluteFrame.minX + 4, y: problem.absoluteFrame.midY)
        #expect(root.uiHitTest(at: problemPoint)?.node.runtimeId == problem.runtimeId)
        for phase in [MouseEvent.Phase.began, .ended] {
            root.onMouseEvent(MouseEvent(window: .empty, button: .left, mousePosition: problemPoint, phase: phase, modifierKeys: [], time: 0))
        }
        root.onKeyEvent(KeyEvent(window: .empty, keyCode: .a, modifiers: [.control], status: .down, time: 0, isRepeated: false))
        root.onKeyEvent(KeyEvent(window: .empty, keyCode: .c, modifiers: [.control], status: .down, time: 1, isRepeated: false))
        #expect(UIClipboard.getString() == "ERROR Sources/Game.swift:3:6 Не найден игрок")
        #expect(root.uiPerformTextEditingCommand(.selectAll))
        UIClipboard.setString("reset")
        #expect(root.uiPerformTextEditingCommand(.copy))
        #expect(!root.uiPerformTextEditingCommand(.cut))
        #expect(UIClipboard.getString() == "ERROR Sources/Game.swift:3:6 Не найден игрок")
        _ = try root.uiTapNode(matching: copyAll)
        #expect(UIClipboard.getString() == "ERROR Sources/Game.swift:3:6 Не найден игрок")

        model.selectOutputTab("Build")
        let lines = (1...80).map { "  Шаг \($0)" }
        model.appendOutput(lines)
        await settle(root)
        let output = try #require(firstSelectableText(in: root.uiTreeRoots()))
        let frame = output.absoluteFrame
        let start = Point(x: frame.minX + 1, y: frame.midY)
        let end = Point(x: frame.midX, y: frame.midY)
        for (point, phase) in [(start, MouseEvent.Phase.began), (end, .changed), (end, .ended)] {
            root.onMouseEvent(MouseEvent(window: .empty, button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 2))
        }
        UIClipboard.setString("reset")
        root.onKeyEvent(KeyEvent(window: .empty, keyCode: .c, modifiers: [.control], status: .down, time: 3, isRepeated: false))
        let selected = try #require(UIClipboard.getString())
        #expect(!selected.isEmpty && lines[0].hasPrefix(selected) && selected != lines[0])
        _ = try root.uiTapNode(matching: copyAll)
        await settle(root)
        #expect(UIClipboard.getString() == lines.joined(separator: "\n"))
    }
    #endif

    private func settle<V: View>(_ root: UIContainerView<V>) async {
        for _ in 0..<10 {
            await Task.yield()
            root.update(1.0 / 60)
            root.layoutIfNeeded()
        }
    }
}
