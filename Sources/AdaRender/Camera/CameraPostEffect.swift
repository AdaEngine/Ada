import Foundation

public enum CameraEffectError: Error {
    case unsupportedCamera
    case unavailableTarget
}

/// A linked camera fragment and the parameter layout checked by the host compiler.
public struct CameraEffectArtifact: Codable, Sendable {
    public let program: CanvasProgram
    public let fragment: ShaderGraphArchive.Fragment

    package init(program: CanvasProgram, fragment: ShaderGraphArchive.Fragment) {
        self.program = program
        self.fragment = fragment
    }

    func validate() throws {
        _ = try program.program()
        let sets = fragment.reflection.descriptorSets
        guard fragment.source == program.source, fragment.entryPoint == "ada_camera_fragment",
              !fragment.wgsl.isEmpty, fragment.defines.isEmpty, sets.count == 1,
              sets[0].sampledImages.count == 1, sets[0].sampledImages[0]?.binding == 0,
              sets[0].samplers.count == 1, sets[0].samplers[1]?.binding == 1,
              sets[0].constantBuffers.isEmpty, sets[0].uniformsBuffers.count == 1,
              let buffer = sets[0].uniformsBuffers[2], buffer.binding == 2, buffer.shaderStage == .fragment,
              buffer.size == (1 + program.uniforms.count) * 16 else {
            throw CanvasError.invalidArtifact
        }
    }
}

/// A camera's parameter overrides. The lock protects copy-on-write values during extraction.
public final class CameraPostEffect: @unchecked Sendable {
    public let artifact: CameraEffectArtifact
    private let lock = NSLock()
    private var values: [Float]
    private let diagnostics: Diagnostics

    // Snapshots share diagnostics so a failed pipeline does not log on every frame.
    private final class Diagnostics: @unchecked Sendable {
        private let lock = NSLock()
        private var previous: String?

        func report(_ message: String) {
            lock.lock()
            defer { lock.unlock() }
            guard previous != message else {
                return
            }
            previous = message
            print("Camera post-effect: " + message)
        }
    }

    public init(artifact: CameraEffectArtifact) throws {
        try artifact.validate()
        self.artifact = artifact
        diagnostics = Diagnostics()
        values = Array(repeating: 0, count: (artifact.program.uniforms.count + 1) * 4)
        for (index, uniform) in artifact.program.uniforms.enumerated() {
            let start = (index + 1) * 4
            values.replaceSubrange(start..<(start + uniform.values.count), with: uniform.values)
        }
    }

    public convenience init(data: Data) throws {
        try self.init(artifact: JSONDecoder().decode(CameraEffectArtifact.self, from: data))
    }

    private init(artifact: CameraEffectArtifact, values: [Float], diagnostics: Diagnostics) {
        self.artifact = artifact
        self.values = values
        self.diagnostics = diagnostics
    }

    package func snapshot() -> CameraPostEffect {
        lock.lock()
        defer { lock.unlock() }
        return CameraPostEffect(artifact: artifact, values: values, diagnostics: diagnostics)
    }

    package func report(_ message: String) {
        diagnostics.report(message)
    }

    public func setValue(_ value: [Float], for name: String) throws {
        guard let index = artifact.program.uniforms.firstIndex(where: { $0.name == name }) else {
            throw CanvasError.invalidParameter(name)
        }
        _ = try artifact.program.uniforms[index].check(value)
        let start = (index + 1) * 4
        lock.lock()
        defer { lock.unlock() }
        values.replaceSubrange(start..<(start + value.count), with: value)
    }

    public func value(for name: String) -> [Float]? {
        guard let index = artifact.program.uniforms.firstIndex(where: { $0.name == name }) else {
            return nil
        }
        let start = (index + 1) * 4
        lock.lock()
        defer { lock.unlock() }
        return Array(values[start..<(start + artifact.program.uniforms[index].values.count)])
    }

    package func packed(width: Float, height: Float, seconds: Float) -> [Float] {
        lock.lock()
        var upload = values
        lock.unlock()
        upload[0] = width
        upload[1] = height
        upload[2] = seconds.truncatingRemainder(dividingBy: 3600)
        return upload
    }

    package func pipeline(base: RenderPipelineDescriptor, device: RenderDevice) throws -> RenderPipeline {
        let fragment = artifact.fragment
        let key = ShaderGraphPipelineStorage.Key(
            device: ObjectIdentifier(device),
            vertex: ObjectIdentifier(base.vertex),
            layout: base.vertexDescriptor,
            variant: "camera",
            defines: [],
            source: fragment.wgsl
        )
        return try ShaderGraphPipelineStorage.shared.resolve(key, device: device, cacheFailure: true) {
            let shader = Shader(source: fragment.wgsl, entryPoint: fragment.entryPoint, stage: .fragment, reflectionData: fragment.reflection)
            shader.compiledShader = try device.compileShader(from: shader)
            var descriptor = base
            descriptor.fragment = shader
            descriptor.debugName = "Camera post-effect"
            #if SAGA_RENDER && canImport(SAGACompiler)
            if let saga = device as? SAGARenderDevice {
                return try SAGARenderPipeline(context: saga.context, descriptor: descriptor)
            }
            #endif
            throw CameraEffectError.unavailableTarget
        }
    }
}
