import AdaAssets
import Foundation

public enum CanvasError: Error, Equatable {
    case invalidArtifact
    case invalidParameter(String)
    case conflictingMaterials
    case unsupportedLayout
}

/// Host input and renderer-independent uniform layout for an imported sprite fragment.
public struct CanvasProgram: Codable, Sendable {
    public struct Uniform: Codable, Sendable {
        public let name: String
        public let kind: String
        public let hint: String
        public let bounds: [Float]
        public let labels: [String]
        public let values: [Float]

        func check(_ value: [Float]) throws -> ShaderGraph.ValueType {
            let types: [String: ShaderGraph.ValueType] = [
                "int": .float, "float": .float, "vec2": .vector2, "vec3": .vector3, "vec4": .vector4, "bool": .bool
            ]
            guard let type = types[kind], value.count == type.componentCount, value.allSatisfy(\.isFinite),
                  kind != "int" || (value[0].rounded() == value[0] && abs(value[0]) <= 16_777_216),
                  kind != "bool" || value == [0] || value == [1],
                  bounds.isEmpty || (bounds.count == 2 && bounds[0] <= value[0] && value[0] <= bounds[1]) else {
                throw CanvasError.invalidParameter(name)
            }
            switch hint {
            case "" where bounds.isEmpty && labels.isEmpty: break
            case "hint_enum" where kind == "int" && !labels.isEmpty && bounds == [0, Float(labels.count - 1)]: break
            case "hint_range" where (kind == "int" || kind == "float") && bounds.count == 2: break
            case "source_color" where kind == "vec4" && bounds.isEmpty: return .color
            default: throw CanvasError.invalidParameter(name)
            }
            return type
        }
    }

    public let version: Int
    public let file: String
    public let source: String
    public let uniforms: [Uniform]
    public let usesTime: Bool

    package func program() throws -> ShaderGraphProgram {
        guard version == 1, !file.isEmpty, !source.isEmpty, source.utf8.count <= 131_072,
              uniforms.count <= 32, Set(uniforms.map(\.name)).count == uniforms.count else {
            throw CanvasError.invalidArtifact
        }
        var parameters = [
            ShaderGraphProgram.Parameter(id: "$region", type: .vector4, defaultValue: [0, 0, 1, 1], slot: 1, displayName: nil)
        ]
        for uniform in uniforms {
            guard !uniform.name.isEmpty, !uniform.name.hasPrefix("$") else { throw CanvasError.invalidArtifact }
            parameters.append(.init(
                id: uniform.name,
                type: try uniform.check(uniform.values),
                defaultValue: uniform.values,
                slot: parameters.count + 1,
                displayName: uniform.name
            ))
        }
        return ShaderGraphProgram(
            target: .sprite,
            renderSettings: .init(mode: .blend),
            source: source,
            parameters: parameters,
            textures: [],
            sourceMap: [:],
            usesTime: usesTime
        )
    }
}

public struct CanvasArtifact: Codable, Sendable {
    public let program: CanvasProgram
    package let fragments: [ShaderGraphArchive.Fragment]

    package init(program: CanvasProgram, fragments: [ShaderGraphArchive.Fragment]) {
        self.program = program
        self.fragments = fragments
    }

    func validate() throws {
        guard fragments.count == 2 else { throw CanvasError.invalidArtifact }
        for (index, fragment) in fragments.enumerated() {
            let name = index == 0 ? "sprite" : "sprite_instanced"
            let sets = fragment.reflection.descriptorSets
            guard fragment.source == ShaderGraphArchive.Fragment.identity(template: name, graphSource: program.source),
                  fragment.entryPoint == "\(name)_fragment", !fragment.wgsl.isEmpty, fragment.defines.isEmpty,
                  sets.count == 2, sets[0].uniformsBuffers.isEmpty, sets[0].constantBuffers.isEmpty,
                  sets[0].sampledImages.count == 1, sets[0].sampledImages[0]?.binding == 0,
                  sets[0].samplers.count == 1, sets[0].samplers[1]?.binding == 1,
                  sets[1].sampledImages.isEmpty, sets[1].samplers.isEmpty, sets[1].constantBuffers.isEmpty,
                  sets[1].uniformsBuffers.count == 1, let buffer = sets[1].uniformsBuffers[ShaderGraphProgram.uniformBinding],
                  buffer.binding == ShaderGraphProgram.uniformBinding, buffer.shaderStage == .fragment,
                  buffer.size == (program.uniforms.count + 2) * 16 else {
                throw CanvasError.invalidArtifact
            }
        }
    }
}

/// Load the host output from a packaged GameAssets resource.
public struct CanvasMaterialAsset: Asset {
    public let artifact: CanvasArtifact
    public var assetMetaInfo: AssetMetaInfo?

    public static func extensions() -> [String] { ["canvasmaterial"] }

    public init(from decoder: any AssetDecoder) throws {
        artifact = try JSONDecoder().decode(CanvasArtifact.self, from: decoder.decode(Data.self))
        _ = try ImportedCanvasMaterial(artifact: artifact)
    }

    public func encodeContents(with encoder: any AssetEncoder) throws {
        try encoder.encode(JSONEncoder().encode(artifact))
    }
}

/// A sprite material with per-instance values. GPU snapshots use ShaderGraphMaterial's lock.
public final class ImportedCanvasMaterial: Codable, Sendable {
    public let artifact: CanvasArtifact
    package let binding: ShaderGraphMaterial
    // Only the most recent region is retained. A previously extracted sprite keeps
    // its own immutable region even when one material is used for different frames.
    private final class Snapshot: @unchecked Sendable {
        private let lock = NSLock()
        private var cached: (region: [Float], revision: UInt64, material: ShaderGraphMaterial)?

        func resolve(_ source: ShaderGraphMaterial, region: [Float]) throws -> ShaderGraphMaterial {
            lock.lock()
            defer { lock.unlock() }
            let revision = source.valueRevision
            if let cached, cached.revision == revision, cached.region == region {
                return cached.material
            }
            let material = source.makeInstance()
            try material.setValue(region, for: "$region")
            cached = (region, revision, material)
            return material
        }

        var error: String? {
            lock.lock()
            defer { lock.unlock() }
            return cached?.material.compilationError
        }
    }

    private let snapshot = Snapshot()
    public var compilationError: String? { binding.compilationError ?? snapshot.error }

    package func prepare(region: [Float], seconds: Float) throws -> ShaderGraphMaterial {
        let material = try snapshot.resolve(binding, region: region)
        material.updateAutomaticTime(seconds.truncatingRemainder(dividingBy: 3600))
        return material
    }

    public init(artifact: CanvasArtifact) throws {
        let program = try artifact.program.program()
        try artifact.validate()
        self.artifact = artifact
        binding = ShaderGraphMaterial(canvas: program, fragments: artifact.fragments)
    }

    public convenience init(data: Data) throws {
        try self.init(artifact: JSONDecoder().decode(CanvasArtifact.self, from: data))
    }

    public func setValue(_ value: [Float], for name: String) throws {
        guard let uniform = artifact.program.uniforms.first(where: { $0.name == name }) else {
            throw CanvasError.invalidParameter(name)
        }
        _ = try uniform.check(value)
        try binding.setValue(value, for: name)
    }

    public func value(for name: String) -> [Float]? { binding.value(for: name) }

    private enum CodingKeys: CodingKey { case artifact, values }

    public convenience init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(artifact: container.decode(CanvasArtifact.self, forKey: .artifact))
        for (name, value) in try container.decode([String: [Float]].self, forKey: .values) {
            try setValue(value, for: name)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(artifact, forKey: .artifact)
        try container.encode(binding.descriptor.values.filter { $0.key != "$region" }, forKey: .values)
    }
}

extension ShaderGraphMaterial {
    package func canvasPipeline(base: RenderPipelineDescriptor, device: RenderDevice, instanced: Bool) throws -> RenderPipeline {
        let fragment = canvasFragments[instanced ? 1 : 0]
        let key = ShaderGraphPipelineStorage.Key(
            device: ObjectIdentifier(device),
            vertex: ObjectIdentifier(base.vertex),
            layout: base.vertexDescriptor,
            variant: "canvas",
            defines: [],
            source: fragment.wgsl
        )
        let pipeline = try ShaderGraphPipelineStorage.shared.resolve(key, device: device, cacheFailure: false) {
            let shader = Shader(source: fragment.wgsl, entryPoint: fragment.entryPoint, stage: .fragment, reflectionData: fragment.reflection)
            shader.compiledShader = try device.compileShader(from: shader)
            var descriptor = base
            descriptor.fragment = shader
            #if SAGA_RENDER && canImport(SAGACompiler)
            if let saga = device as? SAGARenderDevice {
                return try SAGARenderPipeline(context: saga.context, descriptor: descriptor)
            }
            #endif
            throw CanvasError.invalidArtifact
        }
        recordPipelinePreparation()
        return pipeline
    }
}
