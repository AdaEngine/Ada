#if SAGA_RENDER && canImport(SAGACompiler) && canImport(AdaWGSLCompiler) && !SAGA_WEBGPU
    import AdaWGSLCompiler
    import Foundation
    import Synchronization

    /// A viewport creates its own render world on the same device as the editor.
    /// Keep immutable SAGA artifacts on that device across world lifetimes.
    final class BuiltinShaderCache: Sendable {
        private let modules = Mutex(BoundedResourceCache<Data, ShaderModule>(capacity: 96))

        func module(at url: URL, defines: [String], device: SAGARenderDevice) throws -> ShaderModule {
            let features = Dictionary(uniqueKeysWithValues: Set(defines).map { ($0, true) })
            let linked = try ShaderModule.linkedSource(from: url, features: features)
            // Compare the exact compiler input, including imported code. A path or
            // modification date alone cannot identify a linked module or a variant.
            let key = Data(linked.wgsl.utf8)
            if let cached = modules.withLock({ $0.value(for: key, owners: []) { nil } }) {
                return try instantiate(cached, source: linked.wgsl)
            }

            // Do not hold the lock during validation or compilation. Concurrent
            // first loads can race to publish the same valid result. Errors never enter the cache.
            let fresh = try ShaderModule.createModule(from: linked.validated(), device: device)
            let prototype = modules.withLock { $0.value(for: key, owners: []) { fresh } } ?? fresh
            return try instantiate(prototype, source: linked.wgsl)
        }

        // ShaderModule.addShader, Shader.recompile and asset metadata are mutable.
        // Never hand the private prototype or any of its stage wrappers to a caller.
        private func instantiate(_ prototype: ShaderModule, source: String) throws -> ShaderModule {
            var shaders: [ShaderStage: Shader] = [:]
            for stage in prototype.stages {
                guard let original = prototype.getShader(for: stage) else { throw WESLModuleError.invalidEntryPoints }
                let shader = Shader(source: source, entryPoint: original.entryPoint, stage: stage, reflectionData: original.reflectionData)
                shader.compiledShader = original.compiledShader
                shaders[stage] = shader
            }
            return ShaderModule(shaders: shaders, reflectionData: prototype.reflectionData)
        }
    }
#endif
