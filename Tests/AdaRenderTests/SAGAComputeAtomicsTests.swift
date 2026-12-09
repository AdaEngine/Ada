#if SAGA_NATIVE || (os(macOS) && SAGA_METAL_NATIVE_PASS)
    @_spi(Internal) @testable import AdaRender
    import Foundation
    import Testing

    /// The screen probes of specification 014 claim extra probes with an atomic counter in a storage buffer and store
    /// their light in `rgba16f` and `r32f` storage textures, so all three must work from compute on the first platforms.
    @Suite("SAGA compute atomics", .serialized)
    struct SAGAComputeAtomicsTests {
        private static let invocations = 128
        private static let budget = 40
        private static let width = 16

        @Test(.enabled(if: sagaNativeTestDeviceAvailable()))
        func atomicClaimsAreUniqueAndStorageTexturesRoundTrip() async throws {
            #if os(macOS)
                let context = try SAGAMetalRenderBackend().context
            #else
                let context = try SAGAContext.vulkan(debugErrors: true)
            #endif
            let device = SAGARenderDevice(context: context)
            let height = Self.invocations / Self.width
            func texture(_ format: PixelFormat) -> Texture {
                let descriptor = TextureDescriptor(
                    width: Self.width, height: height, pixelFormat: format, textureUsage: [.read, .storage], textureType: .texture2D
                )
                return Texture(gpuTexture: device.createTexture(from: descriptor), sampler: device.createSampler(from: .init()), textureType: .texture2D)
            }
            let light = texture(.rgba_16f)
            let distance = texture(.r32f)
            let reset = try computePipeline(device: device, entryPoint: "resetCounter", source: """
                @group(0) @binding(0) var<storage, read_write> counter: array<atomic<u32>, 1>;
                @compute @workgroup_size(1) fn resetCounter() {
                    atomicStore(&counter[0], 0u);
                }
                """)
            let claim = try computePipeline(device: device, entryPoint: "claim", source: """
                @group(0) @binding(0) var<storage, read_write> counter: array<atomic<u32>, 1>;
                @group(0) @binding(1) var<storage, read_write> claims: array<u32>;
                @group(0) @binding(2) var lightImage: texture_storage_2d<rgba16float, write>;
                @group(0) @binding(3) var distanceImage: texture_storage_2d<r32float, write>;
                @compute @workgroup_size(32) fn claim(@builtin(global_invocation_id) id: vec3u) {
                    let slot = atomicAdd(&counter[0], 1u);
                    if slot < \(Self.budget)u {
                        claims[slot] = id.x + 1u;
                    }
                    let texel = vec2i(i32(id.x % \(Self.width)u), i32(id.x / \(Self.width)u));
                    // Exact in half precision, and above one so that the format is not clamped.
                    textureStore(lightImage, texel, vec4f(f32(id.x) * 0.5, 2.0, -3.0, 64.0));
                    textureStore(distanceImage, texel, vec4f(f32(id.x) * 1.25 + 0.0625, 0.0, 0.0, 0.0));
                }
                """)
            let read = try computePipeline(device: device, entryPoint: "readBack", source: """
                @group(0) @binding(0) var lightImage: texture_2d<f32>;
                @group(0) @binding(1) var distanceImage: texture_2d<f32>;
                @group(0) @binding(2) var<storage, read_write> result: array<vec4f>;
                @compute @workgroup_size(32) fn readBack(@builtin(global_invocation_id) id: vec3u) {
                    let texel = vec2i(i32(id.x % \(Self.width)u), i32(id.x / \(Self.width)u));
                    let value = textureLoad(lightImage, texel, 0);
                    result[id.x * 2u] = value;
                    result[id.x * 2u + 1u] = vec4f(textureLoad(distanceImage, texel, 0).x, 0.0, 0.0, 0.0);
                }
                """)
            let counter = device.createBuffer(label: "Claim counter", length: 16, options: .storageShared)
            let claims = device.createBuffer(label: "Claims", length: Self.budget * 4, options: .storageShared)
            let result = device.createBuffer(label: "Storage readback", length: Self.invocations * 32, options: .storageShared)
            await context.queue.drain()
            for pipeline in [reset, claim, read] {
                #expect(pipeline.isReady, "\(pipeline.creationFailure ?? "pipeline is not ready")")
            }

            let command = device.createCommandQueue().makeCommandBuffer()
            let resetPass = try #require(command.beginComputePass(.init(label: "Reset counter")))
            resetPass.setComputePipelineState(reset)
            resetPass.setResourceSet(.init(bindings: [.init(binding: 0, resource: .buffer(counter))]), index: 0)
            resetPass.dispatch(threadgroups: SIMD3(1, 1, 1))
            resetPass.endComputePass()
            let claimPass = try #require(command.beginComputePass(.init(label: "Claim")))
            claimPass.setComputePipelineState(claim)
            claimPass.setResourceSet(.init(bindings: [
                .init(binding: 0, resource: .buffer(counter)),
                .init(binding: 1, resource: .buffer(claims)),
                .init(binding: 2, resource: .storageTexture(light, mipLevel: 0)),
                .init(binding: 3, resource: .storageTexture(distance, mipLevel: 0))
            ]), index: 0)
            claimPass.dispatch(threadgroups: SIMD3(Self.invocations / 32, 1, 1))
            claimPass.endComputePass()
            let readPass = try #require(command.beginComputePass(.init(label: "Read back")))
            readPass.setComputePipelineState(read)
            readPass.setResourceSet(.init(bindings: [
                .init(binding: 0, resource: .sampledTexture(light, mipLevel: nil)),
                .init(binding: 1, resource: .sampledTexture(distance, mipLevel: nil)),
                .init(binding: 2, resource: .buffer(result))
            ]), index: 0)
            readPass.dispatch(threadgroups: SIMD3(Self.invocations / 32, 1, 1))
            readPass.endComputePass()
            command.commit()

            let count = try await words(counter, count: 1)
            let claimed = try await words(claims, count: Self.budget)
            let values = try await floats(result, count: Self.invocations * 8)
            #expect(context.errorLog.all.isEmpty, "\(context.errorLog.all)")
            // Every invocation counted once; the slots under the budget hold distinct invocations.
            #expect(count == [UInt32(Self.invocations)])
            #expect(Set(claimed).count == Self.budget, "claims: \(claimed)")
            #expect(claimed.allSatisfy { (1...UInt32(Self.invocations)).contains($0) }, "claims: \(claimed)")
            for index in 0..<Self.invocations {
                let light = Array(values[(index * 8)..<(index * 8 + 4)])
                #expect(light == [Float(index) * 0.5, 2, -3, 64], "rgba16f texel \(index): \(light)")
                #expect(values[index * 8 + 4] == Float(index) * 1.25 + 0.0625, "r32f texel \(index)")
            }
        }

        private func words(_ buffer: any Buffer, count: Int) async throws -> [UInt32] {
            let data = try await buffer.readData()
            return data.withUnsafeBytes { raw in
                (0..<count).map { raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self) }
            }
        }

        private func floats(_ buffer: any Buffer, count: Int) async throws -> [Float] {
            let data = try await buffer.readData()
            return data.withUnsafeBytes { raw in
                (0..<count).map { raw.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self) }
            }
        }

        private func computePipeline(device: SAGARenderDevice, entryPoint: String, source: String) throws -> any ComputePipelineState {
            let shader = Shader(source: source, entryPoint: entryPoint, stage: .compute)
            shader.compiledShader = try device.compileShader(from: shader)
            return try #require(device.createComputePipeline(from: .init(shader: shader, debugName: entryPoint)))
        }
    }
#endif
