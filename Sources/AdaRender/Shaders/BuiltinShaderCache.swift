#if SAGA_RENDER && canImport(SAGACompiler) && canImport(AdaWGSLCompiler) && !SAGA_WEBGPU
    import AdaWGSLCompiler
    import Foundation
    import Synchronization

    /// A viewport creates its own render world on the same device as the editor.
    /// Keep immutable SAGA artifacts on that device across world lifetimes.
    final class BuiltinShaderCache: Sendable {
        private struct Variant: Hashable {
            let file: URL
            let features: [String: Bool]
        }

        private struct Link: Sendable {
            let source: WESLHostCompiler.LinkedSource
            let immutable: Bool
        }

        // A slot stays inside the cache lock. Only the immutable snapshot crosses it.
        private final class LinkSlot {
            var link: Link?
        }

        private let links = Mutex(BoundedResourceCache<Variant, LinkSlot>(capacity: 96))
        private let modules = Mutex(BoundedResourceCache<Data, ShaderModule>(capacity: 96))
        private let immutableBundle: BundleLocation?

        // An installed iOS app and its bundled imports cannot change during the
        // lifetime of the device cache. Desktop and simulator bundles can be rebuilt.
        init() {
            #if os(iOS) && !targetEnvironment(simulator) && !targetEnvironment(macCatalyst)
                let location = BundleLocation(Bundle.main.bundleURL)
                immutableBundle = ShaderModule.weslDependencies.values.allSatisfy(location.contains) ? location : nil
            #else
                immutableBundle = nil
            #endif
        }

        init(immutableBundleRoot: URL) {
            immutableBundle = BundleLocation(immutableBundleRoot)
        }

        private struct BundleLocation: Sendable {
            let prefix: String
            let resolvedPrefix: String

            init(_ root: URL) {
                prefix = root.path + "/"
                resolvedPrefix = root.resolvingSymlinksInPath().standardizedFileURL.path + "/"
            }

            func contains(_ url: URL) -> Bool {
                // An outside alias may later be retargeted. A bundled symlink may
                // also lead to writable storage. Both paths must belong to the app.
                // SwiftPM may spell the app directory as /var/... while
                // Bundle.main supplies /private/var/... for the same install.
                let path = url.path
                guard url.isFileURL, !url.pathComponents.contains(".."),
                      path.hasPrefix(prefix) || path.hasPrefix(resolvedPrefix) else {
                    return false
                }
                return url.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(resolvedPrefix)
            }
        }

        func linkedSource(
            at url: URL,
            defines: [String],
            link: (URL, [String: Bool]) throws -> WESLHostCompiler.LinkedSource
        ) throws -> WESLHostCompiler.LinkedSource {
            let features = Dictionary(uniqueKeysWithValues: Set(defines).map { ($0, true) })
            let variant = Variant(file: url, features: features)
            // Keep file I/O and the linker outside the lock. A concurrent reload
            // may win publication. Recheck mutable inputs on every lookup.
            let previous = links.withLock { $0.value(for: variant, owners: []) { nil }?.link }
            if let previous, previous.immutable || previous.source.isCurrent(
                sourceFile: url,
                packageRoot: url.deletingLastPathComponent(),
                features: features,
                dependencies: ShaderModule.weslDependencies
            ) {
                return previous.source
            }
            let linked = try link(url, features)
            let entry = Link(source: linked, immutable: immutableBundle?.contains(url) == true)
            links.withLock { $0.value(for: variant, owners: []) { LinkSlot() }?.link = entry }
            return linked
        }

        func module(at url: URL, defines: [String], device: SAGARenderDevice) throws -> ShaderModule {
            let linked = try linkedSource(at: url, defines: defines) { file, features in
                try ShaderModule.linkedSource(from: file, features: features)
            }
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
