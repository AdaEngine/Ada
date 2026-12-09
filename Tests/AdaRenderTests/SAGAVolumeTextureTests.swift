#if SAGA_NATIVE || (os(macOS) && SAGA_METAL_NATIVE_PASS)
    @_spi(Internal) @testable import AdaRender
    import Foundation
    import Testing

    @Suite("SAGA volume textures", .serialized)
    struct SAGAVolumeTextureTests {
        @Test(.enabled(if: sagaNativeTestDeviceAvailable()))
        func computeWritesEveryVoxelOfAVolumeAndAnotherDispatchReadsItBack() async throws {
            #if os(macOS)
                let context = try SAGAMetalRenderBackend().context
            #else
                let context = try SAGAContext.vulkan(debugErrors: true)
            #endif
            let device = SAGARenderDevice(context: context)
            // Three different extents expose swapped or dropped axes.
            let size = SIMD3<Int>(8, 4, 6)
            let voxels = size.x * size.y * size.z
            var descriptor = TextureDescriptor(
                width: size.x, height: size.y, pixelFormat: .r32f, textureUsage: [.read, .storage], textureType: .texture3D
            )
            descriptor.depth = size.z
            let volume = Texture(
                gpuTexture: device.createTexture(from: descriptor),
                sampler: device.createSampler(from: .init()),
                textureType: .texture3D
            )
            let write = try computePipeline(device: device, entryPoint: "writeVolume", source: """
                @group(0) @binding(0) var volume: texture_storage_3d<r32float, write>;
                @compute @workgroup_size(1) fn writeVolume(@builtin(global_invocation_id) id: vec3u) {
                    textureStore(volume, vec3i(id), vec4f(f32(id.x + 8u * (id.y + 4u * id.z) + 1u), 0.0, 0.0, 0.0));
                }
                """)
            let read = try computePipeline(device: device, entryPoint: "readVolume", source: """
                @group(0) @binding(0) var volume: texture_3d<f32>;
                @group(0) @binding(1) var<storage, read_write> result: array<f32>;
                @compute @workgroup_size(1) fn readVolume(@builtin(global_invocation_id) id: vec3u) {
                    result[id.x + 8u * (id.y + 4u * id.z)] = textureLoad(volume, vec3i(id), 0).x;
                }
                """)
            let result = device.createBuffer(label: "Volume readback", length: voxels * MemoryLayout<Float>.stride, options: .storageShared)
            await context.queue.drain()
            #expect(write.isReady, "\(write.creationFailure ?? "pipeline is not ready")")
            #expect(read.isReady, "\(read.creationFailure ?? "pipeline is not ready")")

            let command = device.createCommandQueue().makeCommandBuffer()
            let writePass = try #require(command.beginComputePass(.init(label: "Write volume")))
            writePass.setComputePipelineState(write)
            writePass.setResourceSet(.init(bindings: [.init(binding: 0, resource: .storageTexture(volume, mipLevel: 0))]), index: 0)
            writePass.dispatch(threadgroups: size)
            writePass.endComputePass()
            let readPass = try #require(command.beginComputePass(.init(label: "Read volume")))
            readPass.setComputePipelineState(read)
            readPass.setResourceSet(.init(bindings: [
                .init(binding: 0, resource: .sampledTexture(volume, mipLevel: nil)),
                .init(binding: 1, resource: .buffer(result))
            ]), index: 0)
            readPass.dispatch(threadgroups: size)
            readPass.endComputePass()
            command.commit()

            let data = try await result.readData()
            let values = data.withUnsafeBytes { raw in
                (0..<voxels).map { raw.loadUnaligned(fromByteOffset: $0 * MemoryLayout<Float>.stride, as: Float.self) }
            }
            let expected = (0..<voxels).map { Float($0 + 1) }
            #expect(values == expected, "volume readback mismatch")
            #expect(context.errorLog.all.isEmpty, "\(context.errorLog.all)")
        }

        private func computePipeline(device: SAGARenderDevice, entryPoint: String, source: String) throws -> any ComputePipelineState {
            let shader = Shader(source: source, entryPoint: entryPoint, stage: .compute)
            shader.compiledShader = try device.compileShader(from: shader)
            return try #require(device.createComputePipeline(from: .init(shader: shader, debugName: entryPoint)))
        }
    }
#endif
