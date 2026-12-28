#if (os(macOS) && canImport(SAGAMetal)) || os(Windows)
    import AdaCorePipelines
    @_spi(AdaEngine) import AdaEngine
    @_spi(Internal) @testable import AdaRender
    @testable import AdaUI
    import Foundation
    import Math
    import Testing

    @testable import AdaEditor

    /// Draws the mounted AdaUI tree through the production tessellator and SAGA draw pass.
    @MainActor
    struct EditorUISnapshotRenderer {
        private let device: any RenderDevice
        private let glass = GlassBackgroundTexture()
        private let world = World(name: "Studio UI snapshots")

        init() throws {
            // The snapshot suite runs in its own process. Pin localization without writing preferences to disk.
            let defaults = UserDefaults.standard
            var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
            let russian = ProcessInfo.processInfo.environment["ADA_SHADER_SNAPSHOT_LANGUAGE"] == "ru"
            arguments[EditorLocalization.preferenceKey] = russian ? EditorLanguage.russian.rawValue : EditorLanguage.english.rawValue
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            unsafe RenderEngine.configurations.preferredBackend = .saga
            try RenderEngine.setupRenderEngine()
            try #require(unsafe RenderEngine.shared.type == .saga, "Run only the snapshot suite in its own Swift test invocation.")
            device = unsafe RenderEngine.shared.renderDevice
            RenderViewTarget.registerComponent()
            world.insertResource(RenderDeviceHandler(renderDevice: device))
            world.insertResource(RenderPipelines(configurator: TextPipeline()))
            world.insertResource(RenderPipelines(configurator: QuadPipeline()))
            world.insertResource(RenderPipelines(configurator: CirclePipeline()))
            world.insertResource(RenderPipelines(configurator: LinePipeline()))
            world.insertResource(RenderPipelines(configurator: LinearGradientPipeline()))
            world.insertResource(RenderPipelines(configurator: GlassPipeline()))
            world.insertResource(UIRenderPipelines(from: world))
            world.insertResource(RenderItems<UITransparentRenderItem>())
            world.insertResource(UIDrawPass())
            world.insertResource(glass)
            world.insertResource(UILayerDrawCache())
            world.setSchedulers([.update])
            world.addSystem(UIRenderTesselationSystem.self)
        }

        func render<Content: View>(_ container: UIContainerView<Content>) async throws -> Image {
            let width = container.frame.width
            let height = container.frame.height
            let target = RenderTexture(size: [Int(width), Int(height)], scaleFactor: 1, format: .bgra8)
            var viewTarget = RenderViewTarget()
            viewTarget.mainTexture = target
            let view = world.spawn { viewTarget }
            defer { world.removeEntity(view) }

            let context = UIGraphicsContext()
            container.draw(in: container.bounds, with: context)
            context.commitDraw()
            var pending = PendingUIGraphicsContext()
            pending.graphicContexts.append(context)
            world.insertResource(pending)
            world.insertResource(UIRenderBuildState())
            await world.runScheduler(.update)
            let items = try #require(world.getResource(RenderItems<UITransparentRenderItem>.self)).items
            try #require(!items.isEmpty, "The transcript produced no draw items.")

            let command = device.createCommandQueue().makeCommandBuffer()
            let bounds = Rect(x: 0, y: 0, width: width, height: height)
            let projection = Transform3D.createUIProjection(width: width, height: height)
            func makePass(clear: Bool) -> any RenderCommandEncoder {
                let pass = command.beginRenderPass(.init(colorAttachments: [
                    .init(
                        texture: target,
                        operation: .init(loadAction: clear ? .clear : .load, storeAction: .store),
                        clearColor: Theme.adaEditor.editorColors.background
                    )
                ]))
                pass.setViewport(bounds)
                pass.setVertexBuffer(GlobalViewUniform(projectionMatrix: projection, viewProjectionMatrix: projection), slot: GlobalBufferIndex.viewUniform)
                return pass
            }
            var pass = makePass(clear: true)
            for item in items {
                if !item.drawData.glassIndexBuffer.isEmpty {
                    // Match UIRenderNode's capture-before-sampling order, including earlier UI batches.
                    pass.endRenderPass()
                    let backdrop = glass.captureTarget(size: [Int(width), Int(height)], scaleFactor: 1)
                    let blit = command.beginBlitPass(BlitPassDescriptor(label: "Snapshot glass background"))
                    let origin = Origin3D(x: 0, y: 0, z: 0)
                    blit.copyTextureToTexture(
                        source: target,
                        sourceOrigin: origin,
                        sourceSize: Size3D(width: Int(width), height: Int(height)),
                        sourceMipLevel: 0,
                        sourceSlice: 0,
                        destination: backdrop,
                        destinationOrigin: origin,
                        destinationMipLevel: 0,
                        destinationSlice: 0
                    )
                    blit.endBlitPass()
                    pass = makePass(clear: false)
                }
                pass.setScissorRect(bounds)
                try UIDrawPass().render(with: pass, world: world, view: view, item: item)
            }
            pass.endRenderPass()
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                command.addCompletedHandler { continuation.resume() }
                command.commit()
            }
            return try #require(try await device.readImage(from: target))
        }
    }

    /// Run in a separate process so the snapshot renderer owns the graphics device.
    @MainActor
    @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["ADA_SHADER_SNAPSHOTS"] != nil))
    struct ShaderPanelSnapshotTests {
        private func checkNameField(_ model: EditorViewModel, renderer: EditorUISnapshotRenderer, output: URL) async throws {
            let panel = EditorBottomPanel(viewModel: model).theme(.adaEditor)
            let container = UIContainerView(rootView: AnyView(panel))
            container.frame = Rect(x: 0, y: 0, width: 720, height: 144)
            container.bounds.size = container.frame.size
            func field(in node: ViewNode) -> ViewNode? {
                if node is TextFieldViewNode {
                    return node
                }
                for child in node.transientEnvironmentChildren {
                    if let input = field(in: child) {
                        return input
                    }
                }
                return nil
            }
            for state in ["idle", "focused", "empty"] {
                if state == "focused" {
                    let input = try #require(field(in: container.viewTree.rootNode))
                    container.focusManager.focus(input)
                } else if state == "empty" {
                    container.focusManager.focus(nil)
                    model.shaderSession.newName = ""
                }
                for _ in 0..<8 {
                    await Task.yield()
                    container.layoutIfNeeded()
                    container.update(1 / 60)
                }
                let input = try #require(field(in: container.viewTree.rootNode))
                let frame = input.absoluteFrame()
                let bounds = try #require(container.viewTree.rootNode.findNodyByAccessibilityIdentifier("AdaEditor.Shader.Name")).absoluteFrame()
                let image = try await renderer.render(container)
                try image.writePNG(to: output.appendingPathComponent("name-\(state).png"))
                let x = Int(frame.maxX) - 12
                let y = Int(frame.midY)
                try #require(x >= 0 && x < image.width && y >= 0 && y < image.height)
                let left = max(0, Int(bounds.minX))
                let right = min(image.width, Int(bounds.maxX))
                let top = max(0, Int(bounds.minY))
                let bottom = min(image.height, Int(bounds.maxY))
                var hasText = false
                var hasBlueBorder = false
                for row in top..<bottom {
                    for column in left..<right {
                        let pixel = image.getPixel(x: column, y: row)
                        if abs(row - y) < 7 && min(pixel.red, pixel.green, pixel.blue) > 0.35 {
                            hasText = true
                        }
                        if pixel.blue > 0.60 && pixel.blue - pixel.red > 0.35 {
                            hasBlueBorder = true
                        }
                    }
                }
                #expect(hasText)
                #expect(hasBlueBorder == (state == "focused"))
                let fill = image.getPixel(x: x, y: y)
                #expect(max(fill.red, fill.green, fill.blue) < 0.25, "Dark shader name input in \(state)")
            }
            model.shaderSession.newName = "Frost"
        }

        @Test func panel() async throws {
            let glyphs: Set<UInt32> = [0xE53B, 0xE3A5, 0xE5CD, 0xEA0B, 0xE161, 0xE5D5, 0xE2C4, 0xE000, 0xE88E, 0xE8F4, 0xE8F5]
            #expect(glyphs.isSubset(of: Set(AdaEditorMaterialSymbolFont.codepoints)))
            let path = try #require(ProcessInfo.processInfo.environment["ADA_SHADER_SNAPSHOTS"])
            let output = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let renderer = try EditorUISnapshotRenderer()
            let model = EditorViewModel(workbench: EditorWorkbenchViewModel(codeFontSize: 14))
            let shader = model.shaderSession
            let directory = output.appendingPathComponent(UUID().uuidString, isDirectory: true)
            shader.newName = "Frost"
            defer { try? FileManager.default.removeItem(at: directory) }
            model.selectOutputTab("Shader Editor")
            try await checkNameField(model, renderer: renderer, output: output)
            shader.create(in: directory)
            try #require(shader.document != nil)
            for width in [Float(1024), 480] {
                if width < 500 {
                    shader.setLive(false)
                    shader.edit("fn sprite(uv: vec2f, tint: vec4f) -> vec4f {\n    return invalid;\n}")
                    shader.report("Frost.wesl:2:12: Unknown identifier 'invalid'")
                }
                let panel = EditorBottomPanel(viewModel: model).theme(.adaEditor)
                let container = UIContainerView(rootView: AnyView(panel))
                container.frame = Rect(x: 0, y: 0, width: width, height: 312)
                container.bounds.size = container.frame.size
                for _ in 0..<8 {
                    await Task.yield()
                    container.layoutIfNeeded()
                    container.update(1 / 60)
                }
                let root = container.viewTree.rootNode
                let actions = ["Close", "Live", "Compile", width < 500 ? "Save" : "Import"]
                let frames = try actions.map { action in
                    let node = try #require(root.findNodyByAccessibilityIdentifier("AdaEditor.Shader." + action))
                    return node.absoluteFrame()
                }
                let first = try #require(frames.first)
                for frame in frames {
                    #expect(abs(frame.midY - first.midY) <= 1)
                    #expect(frame.minX >= 0 && frame.maxX <= width)
                    #expect(frame.width >= 24 && frame.height >= 24)
                }
                for (left, right) in zip(frames, frames.dropFirst()) {
                    #expect(left.maxX <= right.minX)
                }
                let image = try await renderer.render(container)
                try #require(Set(image.data.enumerated().filter { $0.offset.isMultiple(of: 4) }.map(\.element)).count > 8)
                try image.writePNG(to: output.appendingPathComponent("shader-\(Int(width)).png"))
            }
        }
    }

    enum EditorUISnapshot {
        static let enabled = ProcessInfo.processInfo.environment["ADAEDITOR_CHAT_SNAPSHOTS"] == "1"
        private static let recording = ProcessInfo.processInfo.environment["ADAEDITOR_CHAT_SNAPSHOTS_RECORD"] == "1"
        private static let references = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/AgentChatSnapshots/saga-metal", isDirectory: true)
        private static let output = ProcessInfo.processInfo.environment["ADAEDITOR_CHAT_SNAPSHOTS_OUTPUT"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("AdaEditorChatSnapshots", isDirectory: true)

        static func check(_ actual: Image, named name: String) throws {
            // A solid-color readback must never become a reference.
            try #require(Set(actual.data.enumerated().filter { $0.offset.isMultiple(of: 4) }.map(\.element)).count > 8)
            let reference = references.appendingPathComponent("\(name).png")
            if recording {
                try FileManager.default.createDirectory(at: references, withIntermediateDirectories: true)
                try actual.writePNG(to: reference)
                return
            }

            let actualURL = output.appendingPathComponent("\(name)-actual.png")
            guard FileManager.default.fileExists(atPath: reference.path) else {
                try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                try actual.writePNG(to: actualURL)
                Issue.record("Missing reference \(reference.path). Captured \(actualURL.path).")
                return
            }

            let expected = try Image(contentsOf: reference)
            guard actual.width == expected.width, actual.height == expected.height else {
                try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                try actual.writePNG(to: actualURL)
                Issue.record("\(name): expected \(expected.width)×\(expected.height), got \(actual.width)×\(actual.height). Captured \(actualURL.path).")
                return
            }

            var changed: [(x: Int, y: Int)] = []
            for y in 0..<actual.height {
                for x in 0..<actual.width {
                    let a = actual.getPixel(x: x, y: y)
                    let b = expected.getPixel(x: x, y: y)
                    let largest = max(abs(a.red - b.red), abs(a.green - b.green), abs(a.blue - b.blue))
                    if largest > 3.01 / 255 { changed.append((x, y)) }
                }
            }
            // Allow isolated driver rounding without masking a short label or a small chat icon.
            guard Double(changed.count) > Double(actual.width * actual.height) * 0.0001 else {
                return
            }
            var difference = Image(width: actual.width, height: actual.height, color: .black)
            for pixel in changed {
                difference.setPixel(in: [Float(pixel.x), Float(pixel.y)], color: .red)
            }
            let differenceURL = output.appendingPathComponent("\(name)-difference.png")
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            try actual.writePNG(to: actualURL)
            try difference.writePNG(to: differenceURL)
            Issue.record("\(name): \(changed.count) pixels changed. Actual: \(actualURL.path). Diff: \(differenceURL.path).")
        }
    }
#endif
