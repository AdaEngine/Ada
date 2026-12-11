//
//  RenderBackend.swift
//  AdaEngine
//
//  Created by v.prusakov on 10/9/21.
//

import AdaUtils
import Foundation
import Math
#if ((os(Windows) && SAGA_RENDER) || SAGA_METAL) && canImport(SAGACompiler)
import SAGAShaderIR
#endif

public enum TriangleFillMode {
    case fill
    case lines
}

public enum RenderBackendType: String, Sendable {
    case metal
    case webgpu
    /// Native SAGA runtime, using Metal on Apple platforms or Vulkan on other native targets.
    case saga
    case headless
}

/// This protocol describe interface for GPU.
protocol RenderBackend: AnyObject, Sendable {
    var type: RenderBackendType { get }

    /// Returns global ``RenderDevice``.
    var renderDevice: RenderDevice { get }

    /// Create a local render device, that can render only in texture.
    func createLocalRenderDevice() -> RenderDevice

    /// Register a new render window for render backend.
    /// Window in this case is entity that managed a drawables (aka swapchain).
    /// - Throws: Throw error if something went wrong.
    @MainActor func createWindow(_ windowId: WindowID, for surface: RenderSurface, size: SizeInt) throws

    /// Resize registred render window.
    /// - Throws: Throw error if window is not registred.
    @MainActor func resizeWindow(_ windowId: WindowID, newSize: SizeInt) throws

    /// Destroy render window from render backend.
    /// - Throws: Throw error if window is not registred.
    @MainActor func destroyWindow(_ windowId: WindowID) throws

    @MainActor func getRenderWindow(for windowId: WindowID) -> RenderWindow?

    /// Returns render windows
    @MainActor func getRenderWindows() throws -> RenderWindows
}

/// The GPU device instance resposible for rendering and computing.
public protocol RenderDevice: AnyObject, Sendable {
    /// Whether 32-bit float textures support linear sampling on this device.
    var supportsFloat32TextureFiltering: Bool { get }
    /// Whether vertex layouts can advance a buffer once per instance.
    /// Devices without this capability retain expanded vertex geometry.
    var supportsInstancedVertexInputs: Bool { get }
    /// Returns whether this device can encode a backend-native spatial upscale.
    var supportsSpatialUpscaling: Bool { get }

    /// Whether the device supports temporal reconstruction of color, depth and motion.
    var supportsTemporalUpscaling: Bool { get }

    /// Whether this device can create an Apple MetalFX temporal scaler.
    var supportsMetalFXTemporalUpscaling: Bool { get }

    /// Whether NVIDIA DLSS can run on this device, and why not when it cannot.
    var dlssStatus: DLSSRuntimeStatus { get }

    /// Whether fragment shaders can trace rays against acceleration structures on this device.
    var supportsRayQueries: Bool { get }

    /// Creates an acceleration structure, or nil when the device cannot trace rays.
    func createAccelerationStructure(_ kind: AccelerationStructureKind) -> (any AccelerationStructure)?

    /// Supports five HDR geometry targets (40 bytes per pixel), used for material-correct IBL/SSR blending.
    var supportsHybridReflections: Bool { get }
    /// A sixth color attachment for a linear diffuse surface response in the 3D pass.
    var supportsLightingSurfaceBuffer: Bool { get }

    /// Creates an independent temporal history for fixed input/output sizes, or nil when unavailable.
    func createTemporalUpscaler(inputSize: SizeInt, outputSize: SizeInt) -> (any TemporalUpscaler)?

    /// Creates a per-camera GPU occlusion processor, or nil for the CPU visibility fallback.
    func createGPUVisibilityProcessor() -> (any GPUVisibilityProcessor)?

    /// Creates independent per-view meshlet frustum/compaction resources, or nil on unsupported backends.
    func createMeshletVisibilityProcessor() -> (any MeshletVisibilityProcessor)?

    /// Creates GPU frustum culling for shadow views, or nil to keep CPU-culled shadow lists.
    func createGPUShadowCullProcessor() -> (any GPUShadowCullProcessor)?

    /// Whether ``createGPUShadowCullProcessor()`` returns a processor; otherwise shadows stay CPU-culled.
    var supportsGPUShadowCull: Bool { get }

    /// Creates GPU meshlet-cluster culling for shadow views, or nil to keep whole-part shadow culling.
    func createGPUShadowClusterCullProcessor() -> (any GPUShadowClusterCullProcessor)?

    /// Whether ``createGPUShadowClusterCullProcessor()`` returns a processor and render passes support
    /// ``RenderCommandEncoder/multiDrawIndexedIndirect(arguments:offset:maxDrawCount:drawCountBuffer:drawCountOffset:)``.
    var supportsGPUShadowClusterCull: Bool { get }

    /// Whether render passes can issue ``RenderCommandEncoder/multiDrawIndexedIndirect(arguments:offset:drawCount:)``
    /// with a non-zero `firstInstance` in the indirect arguments.
    var supportsMultiDrawIndirect: Bool { get }

    // MARK: - Buffers

    /// Create a new GPU buffer with specific length and options.
    func createBuffer(label: String?, length: Int, options: ResourceOptions) -> Buffer

    /// Create a new GPU buffer with specific data, length and options.
    func createBuffer(label: String?, bytes: UnsafeRawPointer, length: Int, options: ResourceOptions) -> Buffer

    /// Create a new index buffer with specific index, format, data and length.
    func createIndexBuffer(label: String?, format: IndexBufferFormat, bytes: UnsafeRawPointer, length: Int) -> IndexBuffer

    /// Create a new vertex buffer for specific length and binding.
    func createVertexBuffer(label: String?, length: Int, binding: Int) -> VertexBuffer

    // MARK: - Shaders

    /// Compile device specific shader from shader data.
    /// - Throws: Throw an error if something went wrong on compilation.
    func compileShader(from shader: Shader) throws -> any CompiledShader

    /// Create pipeline state from shader.
    func createRenderPipeline(from descriptor: RenderPipelineDescriptor) -> RenderPipeline

    /// Whether ``CommandBuffer/beginComputePass(_:)`` and ``createComputePipeline(from:)`` are available.
    var supportsComputePasses: Bool { get }

    /// Creates a compute pipeline, or nil when the backend does not support compute passes.
    func createComputePipeline(from descriptor: ComputePipelineDescriptor) -> (any ComputePipelineState)?

    /// Create a new GPU sampler from descriptor.
    func createSampler(from descriptor: SamplerDescriptor) -> Sampler

    // MARK: - Uniforms

    /// Create a new uniform buffer with specific length and binding.
    func createUniformBuffer(length: Int, binding: Int) -> UniformBuffer

    // MARK: - Texture

    /// Create a new GPU Texture from descriptor.
    func createTexture(from descriptor: TextureDescriptor) -> GPUTexture

    /// Get image from texture rid.
    func getImage(from texture: Texture) -> Image?

    /// Reads completed GPU pixels into owned CPU memory. Backends without readback may return nil.
    func readImage(from texture: Texture) async throws -> Image?

    func createCommandQueue() -> CommandQueue

    /// Create a new swapchain for specific window.
    @MainActor
    func createSwapchain(from window: WindowID) -> (any Swapchain)?
}

public protocol Swapchain: AnyObject, Sendable {
    var drawablePixelFormat: PixelFormat { get }
    func getNextDrawable(_ renderDevice: RenderDevice) -> (any Drawable)?
}

public protocol Drawable: AnyObject, Sendable {
    var texture: any GPUTexture { get }
    func present() throws
}

/// Devices whose command buffers signal safe reuse after retirement or terminal device loss.
package protocol RenderDeviceWithCommandCompletion {}

extension RenderDevice {
    package var usesSAGAMetal: Bool {
        #if SAGA_METAL && canImport(SAGACompiler)
        (self as? SAGARenderDevice)?.context.shaderOutput == .msl
        #else
        false
        #endif
    }

    package var usesWindowsNativeSAGA: Bool {
        #if os(Windows) && SAGA_RENDER && SAGA_NATIVE && canImport(SAGACompiler)
        guard let output = (self as? SAGARenderDevice)?.context.shaderOutput else {
            return false
        }
        return output == .spirv || output == .hlsl
        #else
        false
        #endif
    }

    package var supportsStudioShadowCache: Bool {
        #if os(macOS)
        true
        #else
        usesWindowsNativeSAGA
        #endif
    }

    package var supportsPackedUIShapeBuffers: Bool {
        #if os(Windows) && SAGA_RENDER && SAGA_NATIVE && canImport(SAGACompiler)
        guard let context = (self as? SAGARenderDevice)?.context else {
            return false
        }
        return context.shaderOutput == .spirv || context.supportsPackedVertexIndexBuffers
        #else
        false
        #endif
    }

    public var supportsFloat32TextureFiltering: Bool { true }
    public var supportsInstancedVertexInputs: Bool { false }
    public func readImage(from texture: Texture) async throws -> Image? {
        getImage(from: texture)
    }

    public func createGPUVisibilityProcessor() -> (any GPUVisibilityProcessor)? { nil }
    public func createMeshletVisibilityProcessor() -> (any MeshletVisibilityProcessor)? { nil }
    public func createGPUShadowCullProcessor() -> (any GPUShadowCullProcessor)? { nil }
    public var supportsGPUShadowCull: Bool { false }
    public func createGPUShadowClusterCullProcessor() -> (any GPUShadowClusterCullProcessor)? { nil }
    public var supportsGPUShadowClusterCull: Bool { false }
    public var supportsMultiDrawIndirect: Bool { false }
    public var supportsComputePasses: Bool { false }
    public func createComputePipeline(from _: ComputePipelineDescriptor) -> (any ComputePipelineState)? { nil }
    public var supportsSpatialUpscaling: Bool { false }
    public var supportsTemporalUpscaling: Bool { false }
    public var supportsMetalFXTemporalUpscaling: Bool { false }
    public var dlssStatus: DLSSRuntimeStatus { .unavailable(reason: "DLSS is not supported by this renderer") }
    public var supportsRayQueries: Bool { false }
    public func createAccelerationStructure(_: AccelerationStructureKind) -> (any AccelerationStructure)? { nil }
    public var supportsHybridReflections: Bool { false }
    public var supportsLightingSurfaceBuffer: Bool { false }
    public func createTemporalUpscaler(inputSize _: SizeInt, outputSize _: SizeInt) -> (any TemporalUpscaler)? { nil }

    /// Create a new GPU buffer with specific length and options.
    @inline(__always)
    public func createBuffer(length: Int, options: ResourceOptions) -> Buffer {
        createBuffer(label: nil, length: length, options: options)
    }

    /// Create a new GPU buffer with specific data, length and options.
    @inline(__always)
    public func createBuffer(bytes: UnsafeRawPointer, length: Int, options: ResourceOptions) -> Buffer {
        unsafe createBuffer(label: nil, bytes: bytes, length: length, options: options)
    }

    /// Create a new index buffer with specific index, format, data and length.
    @inline(__always)
    public func createIndexBuffer(format: IndexBufferFormat, bytes: UnsafeRawPointer, length: Int) -> IndexBuffer {
        unsafe createIndexBuffer(label: nil, format: format, bytes: bytes, length: length)
    }

    /// Create a new vertex buffer for specific length and binding.
    @inline(__always)
    public func createVertexBuffer(length: Int, binding: Int) -> VertexBuffer {
        createVertexBuffer(label: nil, length: length, binding: binding)
    }
}

enum DrawListError: String, LocalizedError {
    case notAGlobalDevice = "RenderDevice isn't a global."
    case windowNotExists = "Required window doesn't exists."
    case failedToGetSurfaceTexture = "Failed to get surface texture."
    case failedToCreateCommandBuffer = "Failed to create command buffer"
    case failedToGetRenderPass = "Cannot get a render pass descriptor for current draw"

    var errorDescription: String? {
        return self.rawValue
    }
}
