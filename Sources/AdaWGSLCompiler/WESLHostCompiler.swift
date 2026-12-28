import Foundation
import SAGACompiler
import SAGAShaderIR
import SAGAValidation

/// Links local WESL source files in-process and validates the generated WGSL.
public enum WESLHostCompiler {
    /// Host-side validation accepts ray queries (`enable wgpu_ray_query`) so shaders that use them can be linked; whether a
    /// device supports them is decided when the stage is compiled for that device.
    static let validationCapabilities: ShaderCapabilities = {
        var capabilities = ShaderCapabilities.referenceDefault
        capabilities.insert(.rayQuery)
        return capabilities
    }()

    public struct Artifact: Codable, Sendable {
        public let wgsl: String
        public let sources: [String]
        public let entryPoints: [EntryPoint]
    }

    public struct EntryPoint: Codable, Sendable {
        public let name: String
        public let stage: String
    }

    public static func compile(
        packageRoot: URL,
        module: String,
        features: [String: Bool] = [:],
        dependencies: [String: URL] = [:]
    ) throws -> Artifact {
        try link(packageRoot: packageRoot, module: module, features: features, dependencies: dependencies).validated()
    }

    /// Keep linking separate from validation so a device can recognize an
    /// already compiled built-in after resolving all imports and feature flags.
    package struct LinkedSource: Sendable {
        package let wgsl: String
        let sources: [String]
        let module: String
        let features: [String: Bool]
        let inputs: WESLLinker.Inputs

        /// Re-resolve the file and all active imports against the current roots.
        package func isCurrent(
            sourceFile: URL, packageRoot: URL, features: [String: Bool], dependencies: [String: URL]
        ) -> Bool {
            guard features == self.features,
                  let entry = try? fileEntry(sourceFile: sourceFile, packageRoot: packageRoot),
                  entry.module == module,
                  let roots = try? resolvedRoots(packageRoot: entry.root, dependencies: dependencies) else {
                return false
            }
            return WESLLinker(roots: roots, features: features).matches(inputs)
        }

        package func validated() throws -> Artifact {
            try artifact(wgsl: wgsl, sources: sources)
        }
    }

    private static func resolvedRoots(packageRoot: URL, dependencies: [String: URL]) throws -> [String: URL] {
        guard dependencies["package"] == nil else {
            throw WESLLinker.Failure("The name package is reserved for the current WESL package")
        }
        var roots = dependencies.mapValues { $0.resolvingSymlinksInPath().standardizedFileURL }
        roots["package"] = packageRoot.resolvingSymlinksInPath().standardizedFileURL
        return roots
    }

    private static func link(
        packageRoot: URL, module: String, features: [String: Bool], dependencies: [String: URL]
    ) throws -> LinkedSource {
        let roots = try resolvedRoots(packageRoot: packageRoot, dependencies: dependencies)
        var linker = WESLLinker(roots: roots, features: features)
        let linked = try linker.link(module)
        return LinkedSource(wgsl: linked.wgsl, sources: linked.sources, module: module, features: features, inputs: linker.inputs)
    }

    /// Links WESL source held in memory as a module of the package at `packageRoot`, so it can import that package's
    /// modules and the dependencies. Shader Graph templates are generated this way.
    public static func compile(
        source: String,
        packageRoot: URL,
        features: [String: Bool] = [:],
        dependencies: [String: URL] = [:]
    ) throws -> Artifact {
        let roots = try resolvedRoots(packageRoot: packageRoot, dependencies: dependencies)
        let module = "package::ada_generated_entry"
        var linker = WESLLinker(roots: roots, features: features)
        linker.sourceOverrides[module] = source
        let linked = try linker.link(module)
        return try artifact(wgsl: linked.wgsl, sources: linked.sources)
    }

    /// Reconstructs the original module and source prefix for a linked compiler diagnostic.
    package static func diagnosticPrefix(
        source: String, file: String, packageRoot: URL, offset: Int
    ) throws -> (file: String, prefix: String)? {
        let entry = "package::ada_generated_entry"
        var linker = WESLLinker(roots: ["package": packageRoot.resolvingSymlinksInPath().standardizedFileURL], features: [:])
        linker.sourceOverrides[entry] = source
        let linked = try linker.link(entry)
        return try linker.originalPrefix(wgsl: linked.wgsl, offset: offset, entry: entry, file: file)
    }

    private static func artifact(wgsl: String, sources: [String]) throws -> Artifact {
        try ShaderCompilerStack.run {
            let validated = try IndependentShaderCompiler().parseAndValidate(.wgsl(wgsl), capabilities: validationCapabilities)
            let entries = validated.module.entryPoints.map { EntryPoint(name: $0.name, stage: $0.stage.rawValue) }
            return Artifact(wgsl: wgsl, sources: sources, entryPoints: entries)
        }
    }

    /// Links a file relative to an explicit shader package root.
    public static func compile(
        sourceFile: URL,
        packageRoot: URL,
        features: [String: Bool] = [:],
        dependencies: [String: URL] = [:]
    ) throws -> Artifact {
        try link(sourceFile: sourceFile, packageRoot: packageRoot, features: features, dependencies: dependencies).validated()
    }

    package static func link(
        sourceFile: URL, packageRoot: URL, features: [String: Bool], dependencies: [String: URL]
    ) throws -> LinkedSource {
        let entry = try fileEntry(sourceFile: sourceFile, packageRoot: packageRoot)
        return try link(packageRoot: entry.root, module: entry.module, features: features, dependencies: dependencies)
    }

    private static func fileEntry(sourceFile: URL, packageRoot: URL) throws -> (module: String, root: URL) {
        let file = sourceFile.resolvingSymlinksInPath().standardizedFileURL
        let root = packageRoot.resolvingSymlinksInPath().standardizedFileURL
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard file.path.hasPrefix(prefix) else {
            throw WESLLinker.Failure("The WESL input must be under its package root.")
        }
        let relative = file.deletingPathExtension().path.dropFirst(prefix.count)
        let components = relative.split(separator: "/").map(String.init)
        let module = components == ["package"] ? "package" : (["package"] + components).joined(separator: "::")
        return (module, root)
    }
}
