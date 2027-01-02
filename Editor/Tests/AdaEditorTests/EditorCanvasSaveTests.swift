@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

@testable import AdaEditor

@Suite("Canvas save")
@MainActor
struct EditorCanvasSaveTests {
    @Test func mountedCanvasEditsAtHigherZoomAndAddsAProjectImage() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World()))
        }
        let directory = try makeProjectDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try makeProject(in: directory)
        let file = try create("Reference Board", using: model)
        let board = model.workbench.canvasDocument(for: file)
        let projectURL = try #require(model.projectURL)
        let assets = projectURL.appendingPathComponent("Assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let png = Image(width: 1, height: 1, data: Data([25, 82, 177, 255]), format: .rgba8)
        try png.pngData().write(to: assets.appendingPathComponent("Reference.png"))
        model.refreshProjectFiles(logsRefresh: false)
        board.addNote()
        let note = try #require(board.selectedNote)
        let root = UIContainerView(rootView: EditorCanvasBoardView(model: board, projectItems: model.projectSidebar.items))
        root.frame = Rect(x: 0, y: 0, width: 1200, height: 800)
        root.bounds.size = root.frame.size
        root.layoutIfNeeded()

        func settle() async {
            for _ in 0..<18 {
                await Task.yield()
                root.update(1 / 60)
                root.layoutIfNeeded()
            }
        }

        func click(_ key: String, x: Float = 0.5, y: Float = 0.5) throws {
            let identifier = "AdaEditor.ProjectCanvas.\(key)"
            let frame = try root.uiNode(matching: .accessibilityIdentifier(identifier)).absoluteFrame
            let point = Point(frame.minX + frame.width * x, frame.minY + frame.height * y)
            if key.hasPrefix("ChooseAsset") {
                let hit = root.uiHitTest(at: point)?.node
                #expect(hit?.accessibilityIdentifier == identifier, "Choose Asset frame \(frame) hit \(hit?.viewType ?? "none")")
            }
            for phase in [MouseEvent.Phase.began, .ended] {
                root.onMouseEvent(.init(
                    window: .empty,
                    button: .left,
                    mousePosition: point,
                    phase: phase,
                    modifierKeys: [],
                    time: 0
                ))
            }
        }

        await settle()
        board.canvas.zoom(by: 1.5, around: .zero)
        await settle()
        try click("NoteText.\(note.id)", x: 0.8, y: 0.75)
        root.onTextInputEvent(.init(window: .empty, text: "Inside the card", action: .insert, time: 0))
        await settle()
        #expect(board.document?.nodes.first?.text == "Inside the card")

        try click("AddElements")
        await settle()
        try click("Add.image")
        await settle()
        let empty = try #require(board.selectedNote)
        try click("ChooseAsset.\(empty.id)")
        await settle()
        try click("Asset.Assets/Reference.png")
        await settle()
        let image = try #require(board.document?.nodes.last)
        #expect(image.type == .image)
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(3)
        while clock.now < deadline {
            if (try? root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ProjectCanvas.ImagePreview.\(image.id)"))) != nil {
                break
            }
            try await Task.sleep(for: .milliseconds(16))
            await settle()
        }
        _ = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ProjectCanvas.ImagePreview.\(image.id)"))
        #expect(model.workbench.saveActiveDocument())
        #expect(try read(file).nodes.last?.assetPath == "Assets/Reference.png")
    }

    @Test func typedCardsKeepProjectRelativeAssetsAndEarlierNotes() throws {
        let directory = try makeProjectDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try makeProject(in: directory)
        let file = try create("Reference Board", using: model)
        let board = model.workbench.canvasDocument(for: file)
        let root = try #require(model.projectURL)
        let assets = root.appendingPathComponent("Assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let candidates = ["Concept.PNG", "Walkthrough.mp4", "Ambience.wav", "Beacon.glb", "Notes.md", "Rule.data"]
        let urls = try candidates.map { name in
            let url = assets.appendingPathComponent(name)
            try Data().write(to: url)
            return url
        }
        let external = directory.appendingPathComponent("External.png")
        try Data().write(to: external)

        board.addNote()
        let earlier = try #require(board.selectedNote)
        board.editNote(earlier.id, text: "First line\nSecond line")
        #expect(model.workbench.saveActiveDocument())
        #expect(try read(file).version == 1)

        board.addText()
        let text = try #require(board.selectedNote)
        board.editNote(text.id, text: "Description")
        board.addTable()
        let table = try #require(board.selectedNote)
        board.editCell(table.id, index: 1, text: "Lantern")
        board.addAssets(urls + [external])
        #expect(model.workbench.saveActiveDocument())

        let saved = try read(file)
        #expect(saved.version == EditorCanvasDocument.legacyAssetVersion)
        #expect(saved.nodes.map(\.type) == [.note, .text, .table, .image, .video, .audio, .model, .document, .asset])
        #expect(saved.nodes.compactMap(\.assetPath) == candidates.map { "Assets/\($0)" })
        #expect(saved.nodes.first?.text == "First line\nSecond line")
        #expect(saved.nodes[1].text == "Description")
        #expect(saved.nodes[2].cells?[1] == "Lantern")
        #expect(board.assetURL(for: saved.nodes[3]) == urls[0].resolvingSymlinksInPath().standardizedFileURL)
        try FileManager.default.removeItem(at: urls[0])
        #expect(board.assetURL(for: saved.nodes[3]) == nil)
    }

    @Test func linkedTextAndImageProduceAProjectModelAndAReopenableScene() async throws {
        let directory = try makeProjectDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let editor = try makeProject(in: directory)
        let file = try create("Buoy", using: editor)
        let board = editor.workbench.canvasDocument(for: file)
        let projectURL = try #require(editor.projectURL)
        let imageURL = projectURL.appendingPathComponent("Assets/Color.png")
        try FileManager.default.createDirectory(at: imageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let image = Image(width: 1, height: 1, data: Data([25, 82, 177, 255]), format: .rgba8)
        let png = try image.pngData()
        try png.write(to: imageURL)
        board.addText()
        let description = try #require(board.selectedNote?.id)
        board.editNote(description, text: "A blue harbor buoy")
        board.addAssets([imageURL])
        let reference = try #require(board.selectedNote?.id)

        let author: EditorCanvasGenerationService.Author = { request in
            #expect(request.input.dropFirst() == [
                ["type": "input_text", "text": "Text reference:\nA blue harbor buoy"],
                ["type": "input_image", "image_url": "data:image/png;base64,\(png.base64EncodedString())", "detail": "auto"],
            ])
            return try await EditorCanvasGenerationService.author(
                request,
                account: .init(accessToken: "fixture-token", accountID: "fixture-account", model: "canvas-test"),
                client: GenerationHTTPFixture(png: png)
            )
        }
        var outputs: [String] = []
        for kind in [EditorCanvasDocument.Kind.model, .scene] {
            board.addMedia(kind)
            let target = try #require(board.selectedNote?.id)
            board.connect(description, to: target)
            board.connect(reference, to: target)
            board.connect(reference, to: target)
            board.connect(target, to: target)
            #expect(board.node(target)?.inputs == [description, reference])
            #expect(board.wires.filter { $0.target.node == target }.map(\.source.node) == [description, reference])
            let job = try #require(board.generate(target, author: author) { outputs.append($0) })
            await job.value
            #expect(board.generationIssues[target] == nil)
            let generated = try #require(board.node(target))
            let modelURL = try #require(board.assetURL(for: generated))
            #expect(Array(try Data(contentsOf: modelURL).prefix(4)) == Array("glTF".utf8))
            if kind == .scene {
                let draft = try #require(generated.draftScene)
                let scene = try EditorSceneModel.decode(from: draft)
                let layout = try #require(scene.entities.first { $0.components[EditorBuiltInComponentType.model3DSource] != nil })
                let assetReference = layout.components[EditorBuiltInComponentType.model3DSource]?["source"]?.stringValue
                #expect(assetReference == "@res://Generated/Canvas/\(modelURL.lastPathComponent)")
                #expect(scene.entities.contains { $0.components[EditorBuiltInComponentType.camera] != nil })
                #expect(scene.entities.contains { $0.components[EditorBuiltInComponentType.directionalLight3D] != nil })
                let files = try FileManager.default.contentsOfDirectory(atPath: modelURL.deletingLastPathComponent().path)
                #expect(files.allSatisfy { !$0.hasSuffix(".ascn") })
                let published = board.saveScene(target)
                let saved = try #require(published, "\(board.generationIssues[target] ?? "Missing published scene")")
                let savedYAML = try String(contentsOf: projectURL.appendingPathComponent(saved), encoding: .utf8)
                #expect(try EditorSceneModel.decode(from: savedYAML) == scene)
                #expect(board.saveScene(target) == nil)
            }
        }
        #expect(outputs.count == 2)
        #expect(Set(outputs).count == 2)
        #expect(board.save())
        board.reloadFromDisk()
        #expect(board.wires.count == 4)
        let saved = try read(file)
        #expect(saved.nodes.last?.inputs == [description, reference])
        #expect(saved.nodes.last?.assetPath?.hasSuffix(".ascn") == true)
    }

    @Test func mountedCanvasConnectsTwoReferencesToOneGenerationSocket() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World()))
        }
        let directory = try makeProjectDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let editor = try makeProject(in: directory)
        let file = try create("Buoy", using: editor)
        let board = editor.workbench.canvasDocument(for: file)
        board.viewportSize = Size(width: 1200, height: 800)
        board.addText()
        let first = try #require(board.selectedNote?.id)
        board.addNote()
        let second = try #require(board.selectedNote?.id)
        board.addMedia(.model)
        let target = try #require(board.selectedNote?.id)
        let root = UIContainerView(rootView: EditorCanvasBoardView(model: board))
        root.frame = Rect(x: 0, y: 0, width: 1200, height: 800)
        root.bounds.size = root.frame.size
        root.layoutIfNeeded()

        func settle() async {
            for _ in 0..<18 {
                await Task.yield()
                root.update(1 / 60)
                root.layoutIfNeeded()
            }
        }

        func frame(_ id: String) throws -> Rect {
            try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ProjectCanvas.Card.\(id)")).absoluteFrame
        }

        func send(_ phase: MouseEvent.Phase, at point: Point) {
            root.onMouseEvent(.init(window: .empty, button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
        }

        await settle()
        for id in [first, second] {
            let source = try frame(id)
            let destination = try frame(target)
            let start = Point(source.maxX + 2, source.midY + EditorCanvasDocument.titleHeight / 2)
            let end = Point(destination.minX - 2, destination.midY + EditorCanvasDocument.titleHeight / 2)
            send(.began, at: start)
            send(.changed, at: end)
            send(.ended, at: end)
            await settle()
        }
        #expect(board.node(target)?.inputs == [first, second])
        #expect(board.wires.count == 2)
    }

    @Test func selectedModelPreviewOwnsPointerDrag() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World()))
        }
        let directory = try makeProjectDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let editor = try makeProject(in: directory)
        let file = try create("Orbit", using: editor)
        let board = editor.workbench.canvasDocument(for: file)
        let projectURL = try #require(editor.projectURL)
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/ShaderGraphSmoke/Assets")
        let assets = projectURL.appendingPathComponent("Assets")
        for path in ["Models/LayeredCrate.gltf", "Effects/checker.png"] {
            let url = assets.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: fixture.appendingPathComponent(path), to: url)
        }
        board.viewportSize = Size(width: 960, height: 640)
        board.addAssets([assets.appendingPathComponent("Models/LayeredCrate.gltf")])
        let node = try #require(board.selectedNote)
        let root = UIContainerView(rootView: EditorCanvasBoardView(model: board, resourceRoot: assets))
        root.frame = Rect(x: 0, y: 0, width: 960, height: 640)
        root.bounds.size = root.frame.size
        board.selectCard(node.id)

        let selector = UINodeSelector.accessibilityIdentifier("AdaEditor.ModelPreview.Viewport")
        for _ in 0..<120 {
            root.update(1 / 60)
            root.layoutIfNeeded()
            if !root.uiFindNodes(matching: selector).isEmpty { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let preview = try root.uiNode(matching: selector).absoluteFrame
        let start = Point(preview.midX, preview.midY)
        let end = start + Point(34, 20)
        let hit = root.uiHitTest(at: start)
        #expect(hit?.node.viewType.contains("OffscreenViewport") == true, "Viewport center hit \(hit?.node.viewType ?? "none")")
        func send(_ phase: MouseEvent.Phase, to point: Point) {
            root.onMouseEvent(.init(window: .empty, button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
        }
        send(.began, to: start)
        send(.changed, to: end)
        send(.ended, to: end)
        #expect(board.node(node.id) == node, "Orbiting in the preview must leave the card in place")
    }

    @Test func resizingAndTintingLegacyTextPreservesItsLinks() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World()))
        }
        let directory = try makeProjectDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let editor = try makeProject(in: directory)
        let file = try create("Buoy", using: editor)
        let board = editor.workbench.canvasDocument(for: file)
        board.viewportSize = Size(width: 1200, height: 800)
        board.addNote()
        let legacy = try #require(board.selectedNote)
        board.editNote(legacy.id, text: "Old text")
        #expect(board.save())
        #expect(try read(file).version == 1)
        board.addMedia(.model)
        let target = try #require(board.selectedNote)
        board.connect(legacy.id, to: target.id)
        board.selectCard(legacy.id)
        board.canvas.zoom(by: 1.5, around: .zero)

        let root = UIContainerView(rootView: EditorCanvasBoardView(model: board))
        root.frame = Rect(x: 0, y: 0, width: 1200, height: 800)
        root.bounds.size = root.frame.size
        root.layoutIfNeeded()

        func settle() async {
            for _ in 0..<18 {
                await Task.yield()
                root.update(1 / 60)
                root.layoutIfNeeded()
            }
        }

        func send(_ phase: MouseEvent.Phase, to point: Point) {
            root.onMouseEvent(.init(window: .empty, button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
        }

        func click(_ id: String) throws {
            let identifier = "AdaEditor.ProjectCanvas.\(id)"
            let frame = try root.uiNode(matching: .accessibilityIdentifier(identifier)).absoluteFrame
            let point = Point(frame.midX, frame.midY)
            let hit = root.uiHitTest(at: point)?.node
            #expect(hit?.accessibilityIdentifier == identifier, "Canvas button frame \(frame) hit \(hit?.viewType ?? "none")")
            send(.began, to: point)
            send(.ended, to: point)
        }

        await settle()
        let frame = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ProjectCanvas.Card.\(legacy.id)")).absoluteFrame
        let corner = Point(frame.maxX + 2, frame.maxY + 2)
        let end = corner + Point(48, 36)
        send(.began, to: corner)
        send(.changed, to: end)
        send(.ended, to: end)
        await settle()
        #expect(board.node(legacy.id)?.cardSize == Size(width: legacy.cardSize.width + 32, height: legacy.cardSize.height + 24))
        try click("CardTint.\(legacy.id)")
        await settle()
        try click("Tint.green")
        await settle()

        let resized = try #require(board.node(legacy.id))
        board.canvas.zoom(by: 1 / 3, around: .zero)
        let zoom = board.canvas.zoom
        board.canvas.setPan(Vector2(1194 - (resized.x + resized.cardSize.width) * zoom, 90 - resized.y * zoom))
        await settle()
        let compactCard = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ProjectCanvas.Card.\(legacy.id)")).absoluteFrame
        let compactTint = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ProjectCanvas.CardTint.\(legacy.id)")).absoluteFrame
        #expect(compactTint.maxX <= compactCard.minX)
        try click("CardTint.\(legacy.id)")
        await settle()
        try click("Tint.amber")
        await settle()
        #expect(board.save())
        board.reloadFromDisk()
        #expect(board.node(legacy.id)?.text == "Old text")
        #expect(board.node(legacy.id)?.tint == .amber)
        #expect(try read(file).version == EditorCanvasDocument.currentVersion)
        #expect(board.node(legacy.id)?.cardSize == Size(width: legacy.cardSize.width + 32, height: legacy.cardSize.height + 24))
        #expect(board.wires.first?.source.node == legacy.id)
    }

    @Test func imageDoesNotPublishAfterItsPromptChanges() async throws {
        let directory = try makeProjectDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let editor = try makeProject(in: directory)
        let file = try create("Buoy", using: editor)
        let board = editor.workbench.canvasDocument(for: file)
        let projectURL = try #require(editor.projectURL)
        var project = try ProjectSystem.loadProject(at: projectURL)
        project.ai.imageGeneration.enabled = true
        let png = try Image(width: 1, height: 1, data: Data([34, 96, 188, 255]), format: .rgba8).pngData()
        let service = EditorAgentImageToolService(
            project: project,
            projectURL: projectURL,
            credentials: ImageFixtureCredentials(),
            httpClient: ImageHTTPFixture(png: png),
            preparesOnly: true
        )
        board.addMedia(.image)
        let node = try #require(board.selectedNote)
        board.editPrompt(node.id, text: "Blue")
        let release = AsyncStream<Void>.makeStream()
        defer { release.continuation.finish() }
        var staged = false
        let run: EditorCanvasGenerationService.Run = { request in
            let image = try await service.generate(prompt: request.prompt, destinationPath: "Generated/Canvas/Fixture.png")
            staged = true
            var iterator = release.stream.makeAsyncIterator()
            _ = await iterator.next()
            return {
                try EditorAgentImageToolService.publish(image, to: projectURL.appendingPathComponent(image.relativePath))
                return .init(assetPath: image.relativePath)
            }
        }
        let job = try #require(board.generate(node.id, run: run) { _ in })
        while !staged && board.isGenerating(node.id) {
            await Task.yield()
        }
        try #require(staged)
        let output = projectURL.appendingPathComponent("Assets/Generated/Canvas/Fixture.png")
        #expect(!FileManager.default.fileExists(atPath: output.path))
        board.editPrompt(node.id, text: "Silver")
        release.continuation.finish()
        await job.value
        #expect(board.node(node.id)?.assetPath == nil)
        #expect(board.generationIssues[node.id] != nil)
        #expect(!FileManager.default.fileExists(atPath: output.path))

        let retry = try #require(board.generate(node.id, run: run) { _ in })
        await retry.value
        #expect(board.node(node.id)?.assetPath == "Assets/Generated/Canvas/Fixture.png")
        #expect(try Data(contentsOf: output) == png)
    }

    @Test func discardingAnOpenCanvasCancelsGenerationBeforeWritingAnAsset() async throws {
        let directory = try makeProjectDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let editor = try makeProject(in: directory)
        let file = try create("Buoy", using: editor)
        let board = editor.workbench.canvasDocument(for: file)
        board.addMedia(.model)
        let target = try #require(board.selectedNote?.id)
        board.editPrompt(target, text: "Buoy")
        let response = AsyncStream<String>.makeStream()
        var published = false
        let author: EditorCanvasGenerationService.Author = { _ in
            var iterator = response.stream.makeAsyncIterator()
            return await iterator.next() ?? "func build(model) { model.box(1, 1, 1); }"
        }
        let job = try #require(board.generate(target, author: author) { _ in published = true })
        await Task.yield()
        editor.workbench.discardDocuments(atOrBelow: file.relativePath)
        response.continuation.yield("func build(model) { model.box(1, 1, 1); }")
        response.continuation.finish()
        await job.value
        #expect(!published)
        #expect(!board.isGenerating(target))
        #expect(board.node(target)?.assetPath == nil)
    }

    @Test func saveAndSaveAllKeepBoardEditsSeparate() throws {
        let directory = try makeProjectDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try makeProject(in: directory)
        let first = try create("Lighthouse", using: model)
        let second = try create("Lighting", using: model)
        let firstBoard = model.workbench.canvasDocument(for: first)
        firstBoard.addNote()
        let firstNote = try #require(firstBoard.document?.nodes.first?.id)
        firstBoard.editNote(firstNote, text: "Light the beacon.")

        let secondBoard = model.workbench.canvasDocument(for: second)
        secondBoard.addNote()
        let secondNote = try #require(secondBoard.document?.nodes.first?.id)
        secondBoard.editNote(secondNote, text: "Set the coast lights.")
        #expect(model.workbench.activeDocument?.isDirty == true)
        #expect(model.workbench.saveActiveDocument())
        #expect(!secondBoard.isDirty)
        #expect(firstBoard.isDirty)
        #expect(try read(first).nodes.isEmpty)
        #expect(try read(second).nodes.map(\.text) == ["Set the coast lights."])

        secondBoard.editNote(secondNote, text: "Set two coast lights.")
        #expect(model.workbench.saveAllDocuments())
        #expect(!firstBoard.isDirty && !secondBoard.isDirty)

        let firstItem = try #require(model.projectSidebar.items.first { $0.relativePath == first.relativePath })
        model.openProjectItem(firstItem)
        #expect(model.workbench.canvasDocument(for: first) === firstBoard)
        #expect(firstBoard.document?.nodes.map(\.text) == ["Light the beacon."])
        model.workbench.closeDocument(id: first.id)
        model.workbench.closeDocument(id: second.id)
        model.openProjectItem(firstItem)
        let secondItem = try #require(model.projectSidebar.items.first { $0.relativePath == second.relativePath })
        model.openProjectItem(secondItem)
        #expect(model.workbench.openDocuments.contains { $0.id == first.id })
        #expect(model.workbench.canvasDocument(for: first).document?.nodes.map(\.text) == ["Light the beacon."])
        #expect(model.workbench.canvasDocument(for: second).document?.nodes.map(\.text) == ["Set two coast lights."])
    }

    @Test func invalidAndExternallyChangedDocumentsAreNeverOverwritten() throws {
        let directory = try makeProjectDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try makeProject(in: directory)
        let file = try create("Lighthouse", using: model)
        let url = URL(fileURLWithPath: try #require(file.absolutePath))
        let board = model.workbench.canvasDocument(for: file)
        board.addNote()
        let changed = Data("{\"version\":42,\"nodes\":[]}".utf8)
        try changed.write(to: url)
        #expect(!model.workbench.saveActiveDocument())
        #expect(board.isDirty)
        model.workbench.closeDocument(id: file.id)
        #expect(model.workbench.activeDocument?.id == file.id)
        #expect(try Data(contentsOf: url) == changed)

        board.reloadFromDisk()
        #expect(board.isDirty)
        board.reloadFromDisk(discardChanges: true)
        #expect(board.isReadOnly)
        #expect(!board.isDirty)
        #expect(board.document == nil)
        #expect(!model.workbench.saveActiveDocument())
        #expect(try Data(contentsOf: url) == changed)
        model.workbench.closeDocument(id: file.id)
        #expect(!model.workbench.openDocuments.contains { $0.id == file.id })
    }

    @Test func dragPersistsOnlyWhenCompleted() throws {
        let directory = try makeProjectDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try makeProject(in: directory)
        let file = try create("Lighthouse", using: model)
        let board = model.workbench.canvasDocument(for: file)
        board.viewportSize = Size(width: 720, height: 480)
        board.canvas.setPan([320, -240])
        board.addNote()
        #expect(model.workbench.saveActiveDocument())
        let note = try #require(board.selectedNote)
        let item = EditorNodeCanvasItem(id: note.id, title: "Lighthouse", position: [note.x, note.y], inputs: [], outputs: [])
        let geometry = EditorNodeCanvasGeometry(nodes: [item], pan: board.canvas.pan, zoom: board.canvas.zoom)
        let origin = geometry.screen(item.position)
        #expect(origin == Vector2(24, 24))
        let start = origin + Vector2(8, 8)
        let end = start + Vector2(40, 20)
        let drag = {
            board.interaction.drag(from: start, to: end, geometry: geometry, wires: [], selection: board.selection, state: board.canvas)
        }

        drag()
        #expect(board.canvas.previewPositions[note.id] != nil)
        #expect(!board.isDirty)
        #expect(try read(file).nodes == [note])
        board.interaction.abort()
        #expect(board.canvas.previewPositions.isEmpty)
        #expect(!board.isDirty)

        drag()
        board.interaction.end(at: end, geometry: geometry)
        #expect(board.canvas.previewPositions.isEmpty)
        #expect(board.isDirty)
        #expect(model.workbench.saveActiveDocument())
        let moved = try #require(read(file).nodes.first)
        #expect(moved.x == note.x + 40 && moved.y == note.y + 20)
    }

    private struct ImageFixtureCredentials: EditorImageCredentialProviding {
        func apiKey() async throws -> String { "fixture-token" }
    }

    private struct ImageHTTPFixture: EditorImageGenerationHTTPClient {
        let png: Data

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            let data = try JSONSerialization.data(withJSONObject: ["data": [["b64_json": png.base64EncodedString()]]])
            return (data, response)
        }
    }

    private struct GenerationHTTPFixture: EditorImageGenerationHTTPClient {
        var png: Data

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let body = try #require(request.httpBody)
            let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(payload["tool_choice"] as? String == "none")
            #expect((payload["tools"] as? [String])?.isEmpty == true)
            let input = try #require(payload["input"] as? [[String: Any]])
            let content = try #require(input.first?["content"] as? [[String: String]])
            #expect(content.last?["image_url"] == "data:image/png;base64,\(png.base64EncodedString())")
            let script = """
                func build(model) {
                    var hull = model.sphere(0.5, 12);
                    model.name(hull, "Buoy");
                    model.material(1, 0.1, 0.3, 0.7);
                    model.paint(hull, 1);
                }
                """
            let event: [String: Any] = [
                "type": "response.completed",
                "response": ["output": [["type": "message", "content": [["type": "output_text", "text": script]]]]],
            ]
            let data = try JSONSerialization.data(withJSONObject: event)
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (Data("data: ".utf8) + data, response)
        }
    }

    private func makeProjectDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CanvasSave-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeProject(in directory: URL) throws -> EditorViewModel {
        let store = EditorProjectStore(storageURL: directory.appendingPathComponent("projects.json"))
        let project = try store.createProject(named: "Island", at: directory)
        return EditorViewModel(project: project)
    }

    private func create(_ name: String, using model: EditorViewModel) throws -> EditorAssetDocument {
        model.presentNewFileDialog(kind: .canvas)
        model.newFileName = name
        try #require(model.createNewFile())
        guard case let .asset(file)? = model.workbench.activeDocument else {
            throw CocoaError(.fileReadUnknown)
        }
        return file
    }

    private func read(_ file: EditorAssetDocument) throws -> EditorCanvasDocument {
        let url = URL(fileURLWithPath: try #require(file.absolutePath))
        return try JSONDecoder().decode(EditorCanvasDocument.self, from: Data(contentsOf: url))
    }
}
