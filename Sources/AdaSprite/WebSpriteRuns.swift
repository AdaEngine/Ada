#if os(WASI)
    import AdaAssets
    import AdaECS
    import AdaRender
    import Math

    /// A SpriteRun already has the two vec4s needed per instance. Move depth and UVs to
    /// the four corners of each run instead of expanding every sprite to 96 bytes.
    struct WebSpriteRuns: Sendable {
        struct Corner: Sendable {
            let position: Vector3
            let uv: Vector2
        }

        private struct Buffers: Sendable {
            var corners: (any Buffer)?
            var quads: (any Buffer)?
        }

        private var pipelines: RenderPipelines<WebRunPipeline>?
        private var buffers: [Buffers] = []
        private var slot = 0
        private(set) var corners = BufferData<Corner>(label: "Sprite Run Corners", elements: [])
        private(set) var quads = BufferData<SpriteRun.Quad>(label: "Sprite Run Quads", elements: [])
        private(set) var cornerOffsets: [Int] = []
        private(set) var isActive = false

        mutating func begin(_ runs: [SpriteRun], enabled: Bool) {
            isActive = enabled
            guard enabled else {
                return
            }
            quads.elements.removeAll(keepingCapacity: true)
            quads.elements.reserveCapacity(runs.reduce(0) { $0 + $1.quads.count })
            corners.elements.removeAll(keepingCapacity: true)
            corners.elements.reserveCapacity(runs.count * 4)
            if cornerOffsets.count < runs.count {
                cornerOffsets = Array(repeating: 0, count: runs.count)
            }
        }

        // Only a drawable run can read its texture. A filtered or empty group may
        // reference an animated texture whose first frame hasn't been loaded yet.
        mutating func append(_ run: SpriteRun, index: Int) {
            let uv = run.texture.textureCoordinates
            cornerOffsets[index] = corners.count * MemoryLayout<Corner>.stride
            corners.append(Corner(position: [0, 0, run.layer], uv: uv[0]))
            corners.append(Corner(position: [1, 0, run.layer], uv: uv[1]))
            corners.append(Corner(position: [1, 1, run.layer], uv: uv[2]))
            corners.append(Corner(position: [0, 1, run.layer], uv: uv[3]))
            quads.elements.append(contentsOf: run.quads)
        }

        mutating func pipeline(device: RenderDevice) -> RenderPipeline {
            var cached = pipelines ?? RenderPipelines(configurator: WebRunPipeline())
            let result = cached.pipeline(device: device)
            pipelines = cached
            return result
        }

        mutating func upload(to device: RenderDevice) {
            let frames = max(1, unsafe RenderEngine.configurations.maxFramesInFlight)
            if buffers.count != frames { buffers = Array(repeating: Buffers(), count: frames) }
            slot = (slot + 1) % frames
            quads.buffer = buffers[slot].quads
            corners.buffer = buffers[slot].corners
            quads.write(to: device)
            corners.write(to: device)
            buffers[slot] = Buffers(corners: corners.buffer, quads: quads.buffer)
        }
    }

    private struct WebRunPipeline: RenderPipelineConfigurator {
        let shader = ShaderModule.loadRequiredBuiltin(at: "Assets/sprite_run", from: .adaModule)

        func configurate(with _: RenderPipelineEmptyConfiguration) -> RenderPipelineDescriptor {
            var descriptor = RenderPipelineDescriptor(vertex: shader.asset.requiredShader(for: .vertex))
            descriptor.fragment = shader.asset.getShader(for: .fragment)
            descriptor.debugName = "Web Sprite Run Pipeline"
            descriptor.backfaceCulling = false
            descriptor.vertexDescriptor.attributes.append([
                .attribute(.vector3, name: "a_Corner", bufferIndex: 0),
                .attribute(.vector2, name: "a_UV", bufferIndex: 0),
            ])
            descriptor.vertexDescriptor.attributes.append([
                .attribute(.vector4, name: "i_Rect", bufferIndex: 1),
                .attribute(.vector4, name: "i_Color", bufferIndex: 1),
            ])
            descriptor.vertexDescriptor.layouts[0] = .init(stride: MemoryLayout<WebSpriteRuns.Corner>.stride)
            descriptor.vertexDescriptor.layouts[1] = .init(stride: MemoryLayout<SpriteRun.Quad>.stride, stepFunction: .perInstance)
            descriptor.colorAttachments = [.init(format: .bgra8, isBlendingEnabled: true)]
            return descriptor
        }
    }
#endif
