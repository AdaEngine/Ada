#if SAGA_METAL_NATIVE_PASS && canImport(MetalFX) && (os(macOS) || os(iOS))
import Math
import Metal
@unsafe @preconcurrency import MetalFX
import SAGAMetal
import SAGATypes
import Synchronization

/// The scaler factories use the same Metal device as the SAGA resource queue.
final class SAGAMetalFX: Sendable {
    private struct SpatialKey: Hashable {
        let input: SizeInt
        let output: SizeInt
        let inputFormat: PixelFormat
        let outputFormat: PixelFormat
    }

    let device: any MTLDevice
    let supportsSpatial: Bool
    let supportsTemporal: Bool
    private let spatialScalers = Mutex<[SpatialKey: SAGAMetalFXSpatialScaler]>([:])

    init(device: any MTLDevice) {
        self.device = device
        supportsSpatial = MTLFXSpatialScalerDescriptor.supportsDevice(device)
        supportsTemporal = MTLFXTemporalScalerDescriptor.supportsDevice(device)
    }

    func encodeSpatial(source: Texture, destination: Texture, commands: SAGACommandBuffer) -> Bool {
        guard supportsSpatial, let source = source.gpuTexture as? SAGAGPUTexture,
            let destination = destination.gpuTexture as? SAGAGPUTexture,
            source !== destination, source.context === commands.context, destination.context === commands.context,
            source.size.width <= destination.size.width, source.size.height <= destination.size.height,
            source.size != destination.size,
            let inputFormat = source.pixelFormat.metalFXFormat, let outputFormat = destination.pixelFormat.metalFXFormat
        else { return false }

        let key = SpatialKey(input: source.size, output: destination.size, inputFormat: source.pixelFormat, outputFormat: destination.pixelFormat)
        let scaler = spatialScalers.withLock { cache -> SAGAMetalFXSpatialScaler? in
            if let cached = cache[key] {
                return cached
            }
            let descriptor = MTLFXSpatialScalerDescriptor()
            descriptor.inputWidth = key.input.width
            descriptor.inputHeight = key.input.height
            descriptor.outputWidth = key.output.width
            descriptor.outputHeight = key.output.height
            descriptor.colorTextureFormat = inputFormat
            descriptor.outputTextureFormat = outputFormat
            descriptor.colorProcessingMode = inputFormat == .rgba16Float ? .hdr : .perceptual
            guard let native = descriptor.makeSpatialScaler(device: device) else {
                return nil
            }
            let created = SAGAMetalFXSpatialScaler(native)
            if cache.count >= 8, let expired = cache.keys.first { cache.removeValue(forKey: expired) }
            cache[key] = created
            return created
        }
        guard let scaler, source.supportsMetalFX(usage: scaler.inputUsage), destination.supportsMetalFX(usage: scaler.outputUsage) else {
            return false
        }
        commands.appendMetalFXPass("MetalFX Spatial", inputs: [source], output: destination) { buffer, textures in
            scaler.encode(input: textures[0], output: textures[1], buffer: buffer)
        }
        commands.retainUntilRetired(scaler)
        return true
    }
}

private final class SAGAMetalFXSpatialScaler: Sendable {
    let inputUsage: MTLTextureUsage
    let outputUsage: MTLTextureUsage
    private let native: Mutex<any MTLFXSpatialScaler>

    init(_ scaler: sending any MTLFXSpatialScaler) {
        inputUsage = scaler.colorTextureUsage
        outputUsage = scaler.outputTextureUsage
        native = Mutex(scaler)
    }

    func encode(input: any MTLTexture, output: any MTLTexture, buffer: any MTLCommandBuffer) {
        native.withLock { scaler in
            scaler.colorTexture = input
            scaler.outputTexture = output
            scaler.inputContentWidth = input.width
            scaler.inputContentHeight = input.height
            scaler.encode(commandBuffer: buffer)
            scaler.colorTexture = nil
            scaler.outputTexture = nil
        }
    }
}

final class SAGAMetalFXTemporalUpscaler: TemporalUpscaler, Sendable {
    private let native: Mutex<any MTLFXTemporalScaler>
    private let requiredUsages: [MTLTextureUsage]
    private let needsReset = Mutex(false)
    private let context: SAGAContext
    private let inputSize: SizeInt
    private let outputSize: SizeInt

    init?(context: SAGAContext, metalFX: SAGAMetalFX, inputSize: SizeInt, outputSize: SizeInt) {
        guard metalFX.supportsTemporal, inputSize.width > 0, inputSize.height > 0,
            outputSize.width >= inputSize.width, outputSize.height >= inputSize.height else { return nil }
        let descriptor = MTLFXTemporalScalerDescriptor()
        descriptor.inputWidth = inputSize.width
        descriptor.inputHeight = inputSize.height
        descriptor.outputWidth = outputSize.width
        descriptor.outputHeight = outputSize.height
        descriptor.colorTextureFormat = .rgba16Float
        descriptor.depthTextureFormat = .depth32Float
        descriptor.motionTextureFormat = .rgba16Float
        descriptor.reactiveMaskTextureFormat = .bgra8Unorm
        descriptor.outputTextureFormat = .rgba16Float
        descriptor.isAutoExposureEnabled = false
        descriptor.isReactiveMaskTextureEnabled = true
        guard let scaler = descriptor.makeTemporalScaler(device: metalFX.device) else {
            return nil
        }
        self.context = context
        self.inputSize = inputSize
        self.outputSize = outputSize
        requiredUsages = [
            scaler.colorTextureUsage, scaler.depthTextureUsage, scaler.motionTextureUsage,
            scaler.reactiveTextureUsage, scaler.outputTextureUsage,
        ]
        native = Mutex(scaler)
    }

    func encode(
        commandBuffer: CommandBuffer,
        color: Texture,
        depth: Texture,
        motion: Texture,
        reactive: Texture,
        output: Texture,
        jitter: Vector2,
        reset: Bool
    ) -> Bool {
        guard let commands = commandBuffer as? SAGACommandBuffer, commands.context === context,
            let color = color.gpuTexture as? SAGAGPUTexture, let depth = depth.gpuTexture as? SAGAGPUTexture,
            let motion = motion.gpuTexture as? SAGAGPUTexture, let reactive = reactive.gpuTexture as? SAGAGPUTexture,
            let output = output.gpuTexture as? SAGAGPUTexture else { return false }
        let inputs = [color, depth, motion, reactive]
        let textures = inputs + [output]
        let formats: [PixelFormat] = [.rgba_16f, .depth_32f, .rgba_16f, .bgra8, .rgba_16f]
        guard inputs.allSatisfy({ $0.size == inputSize && $0 !== output }), output.size == outputSize,
            zip(textures, zip(formats, requiredUsages)).allSatisfy({ texture, requirement in
                texture.context === context && texture.pixelFormat == requirement.0 && texture.supportsMetalFX(usage: requirement.1)
            }) else { return false }
        commands.appendMetalFXPass("MetalFX Temporal", inputs: inputs, output: output) { [self] buffer, textures in
            native.withLock { scaler in
                scaler.colorTexture = textures[0]
                scaler.depthTexture = textures[1]
                scaler.motionTexture = textures[2]
                scaler.reactiveMaskTexture = textures[3]
                scaler.outputTexture = textures[4]
                scaler.inputContentWidth = inputSize.width
                scaler.inputContentHeight = inputSize.height
                scaler.jitterOffsetX = jitter.x
                scaler.jitterOffsetY = jitter.y
                // Motion is current-to-previous top-left UV displacement, excluding jitter.
                scaler.motionVectorScaleX = Float(inputSize.width)
                scaler.motionVectorScaleY = Float(inputSize.height)
                scaler.isDepthReversed = false
                scaler.preExposure = 1
                let failed = needsReset.withLock { value in
                    defer { value = false }
                    return value
                }
                scaler.reset = reset || failed
                scaler.encode(commandBuffer: buffer)
                scaler.colorTexture = nil
                scaler.depthTexture = nil
                scaler.motionTexture = nil
                scaler.reactiveMaskTexture = nil
                scaler.outputTexture = nil
            }
        }
        commands.observeSubmissionResult { [self] success in
            if !success { needsReset.withLock { $0 = true } }
        }
        return true
    }
}

extension SAGACommandBuffer {
    func encodeSpatialUpscale(source: Texture, destination: Texture) -> Bool {
        context.metalFX?.encodeSpatial(source: source, destination: destination, commands: self) ?? false
    }

    func appendMetalFXPass(
        _ label: String,
        inputs: [SAGAGPUTexture],
        output: SAGAGPUTexture,
        record: @escaping @MainActor @Sendable (any MTLCommandBuffer, [any MTLTexture]) -> Void
    ) {
        append {
            let reads = try inputs.map { try $0.slot.get() }
            let write = try output.slot.get()
            let uses = Set(reads).map { NativePass.Use($0, .read) } + [NativePass.Use(write, .write)]
            return .native(NativePass.onMainActor(label: label, uses: uses) { context in
                guard let metal = context as? MetalNativePassContext else { throw MetalInterop.NativePassError.unsupportedRenderer }
                try record(metal.commandBuffer, (reads + [write]).map { try metal.texture($0) })
            })
        }
    }
}

private extension SAGAGPUTexture {
    func supportsMetalFX(usage required: MTLTextureUsage) -> Bool {
        metalFXUsage.isSuperset(of: required) && isSingleLevelMetalFXTexture
    }
}

private extension PixelFormat {
    var metalFXFormat: MTLPixelFormat? {
        switch self {
        case .rgba8: .rgba8Unorm
        case .bgra8: .bgra8Unorm
        case .bgra8_srgb: .bgra8Unorm_srgb
        case .rgba_16f: .rgba16Float
        default: nil
        }
    }
}
#endif
