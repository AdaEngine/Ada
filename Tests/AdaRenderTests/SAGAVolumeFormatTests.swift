#if SAGA_NATIVE || (os(macOS) && SAGA_METAL_NATIVE_PASS)
    @_spi(Internal) @testable import AdaRender
    import Foundation
    import Testing

    /// The surface cache of specification 013 stores light and colour in `rgba16f` and `rgba8` volumes, so both must be
    /// written by compute, loaded exactly and sampled with linear filtering on the first platforms.
    @Suite("SAGA volume formats", .serialized)
    struct SAGAVolumeFormatTests {
        @Test(.enabled(if: sagaNativeTestDeviceAvailable()))
        func rgba16fVolumeIsWrittenLoadedAndFiltered() async throws {
            let values = try await roundTrip(
                format: .rgba_16f,
                storageFormat: "rgba16float",
                // Exact in half precision, and above one so that the format is not clamped.
                value: "vec4f(f32(id.x) * 2.0, f32(id.y) + 4.0, f32(id.z) * 0.5, 8.0)"
            )
            #expect(values.loaded == (0..<values.voxels).map { index in
                let x = Float(index % 4), y = Float(index / 4 % 4), z = Float(index / 16)
                return [x * 2, y + 4, z * 0.5, 8]
            }.flatMap { $0 }, "rgba16f load mismatch")
            // Halfway between voxels 1 and 2 along x, the red channel is the mean of 2 and 4.
            #expect(abs(values.filtered.x - 3) < 0.01, "rgba16f filtering: \(values.filtered)")
            #expect(abs(values.filtered.w - 8) < 0.01)
        }

        @Test(.enabled(if: sagaNativeTestDeviceAvailable()))
        func rgba8VolumeIsWrittenLoadedAndFiltered() async throws {
            let values = try await roundTrip(
                format: .rgba8,
                storageFormat: "rgba8unorm",
                value: "vec4f(f32(id.x) / 4.0, f32(id.y) / 4.0, f32(id.z) / 4.0, 1.0)"
            )
            for index in 0..<values.voxels {
                let expected: [Float] = [Float(index % 4) / 4, Float(index / 4 % 4) / 4, Float(index / 16) / 4, 1]
                for channel in 0..<4 {
                    #expect(abs(values.loaded[index * 4 + channel] - expected[channel]) < 0.005, "rgba8 voxel \(index)")
                }
            }
            #expect(abs(values.filtered.x - 0.375) < 0.01, "rgba8 filtering: \(values.filtered)")
        }

        private struct Readback {
            let voxels: Int
            let loaded: [Float]
            let filtered: SIMD4<Float>
        }

        private func roundTrip(format: PixelFormat, storageFormat: String, value: String) async throws -> Readback {
            #if os(macOS)
                let context = try SAGAMetalRenderBackend().context
            #else
                let context = try SAGAContext.vulkan(debugErrors: true)
            #endif
            let device = SAGARenderDevice(context: context)
            let size = 4
            let voxels = size * size * size
            var descriptor = TextureDescriptor(width: size, height: size, pixelFormat: format, textureUsage: [.read, .storage], textureType: .texture3D)
            descriptor.depth = size
            let volume = Texture(
                gpuTexture: device.createTexture(from: descriptor),
                sampler: device.createSampler(from: .init()),
                textureType: .texture3D
            )
            let sampler = device.createSampler(from: .init(minFilter: .linear, magFilter: .linear, mipFilter: .notMipmapped))
            let write = try computePipeline(device: device, entryPoint: "writeVolume", source: """
                @group(0) @binding(0) var volume: texture_storage_3d<\(storageFormat), write>;
                @compute @workgroup_size(1) fn writeVolume(@builtin(global_invocation_id) id: vec3u) {
                    textureStore(volume, vec3i(id), \(value));
                }
                """)
            let read = try computePipeline(device: device, entryPoint: "readVolume", source: """
                @group(0) @binding(0) var volume: texture_3d<f32>;
                @group(0) @binding(1) var<storage, read_write> result: array<vec4f>;
                @group(0) @binding(2) var volumeSampler: sampler;
                @compute @workgroup_size(1) fn readVolume(@builtin(global_invocation_id) id: vec3u) {
                    result[id.x + 4u * (id.y + 4u * id.z)] = textureLoad(volume, vec3i(id), 0);
                    if id.x == 0u && id.y == 0u && id.z == 0u {
                        // The centre of voxel 1 is at 1.5 / 4, the centre of voxel 2 at 2.5 / 4: halfway is 2 / 4.
                        result[64] = textureSampleLevel(volume, volumeSampler, vec3f(0.5, 0.125, 0.125), 0.0);
                    }
                }
                """)
            let result = device.createBuffer(label: "Volume readback", length: (voxels + 1) * 16, options: .storageShared)
            await context.queue.drain()
            #expect(write.isReady, "\(write.creationFailure ?? "pipeline is not ready")")
            #expect(read.isReady, "\(read.creationFailure ?? "pipeline is not ready")")

            let command = device.createCommandQueue().makeCommandBuffer()
            let writePass = try #require(command.beginComputePass(.init(label: "Write volume")))
            writePass.setComputePipelineState(write)
            writePass.setResourceSet(.init(bindings: [.init(binding: 0, resource: .storageTexture(volume, mipLevel: 0))]), index: 0)
            writePass.dispatch(threadgroups: SIMD3(size, size, size))
            writePass.endComputePass()
            let readPass = try #require(command.beginComputePass(.init(label: "Read volume")))
            readPass.setComputePipelineState(read)
            readPass.setResourceSet(.init(bindings: [
                .init(binding: 0, resource: .sampledTexture(volume, mipLevel: nil)),
                .init(binding: 1, resource: .buffer(result)),
                .init(binding: 2, resource: .sampler(sampler))
            ]), index: 0)
            readPass.dispatch(threadgroups: SIMD3(size, size, size))
            readPass.endComputePass()
            command.commit()

            let data = try await result.readData()
            let floats = data.withUnsafeBytes { raw in
                (0..<((voxels + 1) * 4)).map { raw.loadUnaligned(fromByteOffset: $0 * MemoryLayout<Float>.stride, as: Float.self) }
            }
            #expect(context.errorLog.all.isEmpty, "\(context.errorLog.all)")
            let tail = floats.suffix(4)
            return Readback(
                voxels: voxels,
                loaded: Array(floats.prefix(voxels * 4)),
                filtered: SIMD4(tail[tail.startIndex], tail[tail.startIndex + 1], tail[tail.startIndex + 2], tail[tail.startIndex + 3])
            )
        }

        private func computePipeline(device: SAGARenderDevice, entryPoint: String, source: String) throws -> any ComputePipelineState {
            let shader = Shader(source: source, entryPoint: entryPoint, stage: .compute)
            shader.compiledShader = try device.compileShader(from: shader)
            return try #require(device.createComputePipeline(from: .init(shader: shader, debugName: entryPoint)))
        }
    }
#endif
