//
//  RenderEngine.swift
//  AdaEngine
//
//  Created by v.prusakov on 10/25/21.
//

import Foundation
#if WASM && canImport(JavaScriptKit)
import JavaScriptKit
#endif
import Math
#if ADA_OPENXR
import SAGAVulkan
#endif
import Synchronization

/// Global information about buffer index.
public enum GlobalBufferIndex {
    public static let viewUniform: Int = 2
    /// Reserved vertex-stage uniform for sequential layered rendering on Metal.
    public static let renderTargetLayer: Int = 30
}

/// Controls whether the renderer draws at native resolution or upscales a lower-resolution frame.
public enum RenderUpscalingMode: Sendable, Equatable {
    /// Render directly at the output resolution.
    case disabled

    /// Use the backend's spatial upscaler when it is available.
    ///
    /// The scale is clamped to `0.5...1`. The SAGA backend currently renders at native resolution.
    case spatial(renderScale: Float)
}

/// Presentation pacing is independent of image quality and internal resolution.
public enum RenderPresentationMode: Sendable, Equatable {
    case synchronized
    /// Prefer the latest completed frame at refresh. Supported by mailbox-capable Windows Vulkan surfaces.
    case synchronizedLatest
    case uncapped
}

/// Render Engine is object that manage a GPU.
public final class RenderEngine: RenderBackend, Sendable {
    public struct Configuration {
        /// The maximum number of frames in flight.
        public var maxFramesInFlight: Int = 3

        /// The preferred backend to use for rendering.
        public var preferredBackend: RenderBackendType?

        /// The upscaling mode used for window render targets.
        ///
        /// iOS requests 75% spatial scaling. SAGA renders at native resolution for this request.
        /// Other platforms default to `.disabled`.
        public var upscaling: RenderUpscalingMode = {
            #if os(iOS)
                .spatial(renderScale: 0.75)
            #else
                .disabled
            #endif
        }()

        public init() {}
    }

    /// Setup configuration for render engine
    nonisolated(unsafe) public static var configurations: Configuration = Configuration()
    /// Configure before creating render windows, like configurations above.
    nonisolated(unsafe) public static var presentationMode: RenderPresentationMode = .synchronized

    /// Return instance of render engine for specific backend.
    nonisolated(unsafe) public private(set) static var shared: RenderEngine!

    private let renderBackend: RenderBackend
    let fallbackTextures = Mutex<[Texture2D.Fallback: Texture2D]>([:])

    var supportsDeferredWindowFrames: Bool {
        #if (os(macOS) || os(iOS)) && SAGA_METAL && canImport(SAGACompiler)
        renderBackend is SAGAMetalRenderBackend
        #else
        false
        #endif
    }

    #if os(Windows) || os(Linux)
        package func retryWindowPresentationIfNeeded(_ id: WindowID) {
            #if SAGA_RENDER && SAGA_NATIVE && canImport(SAGAVulkan) && canImport(SAGACompiler)
                (renderBackend as? SAGANativeRenderBackend)?.window(for: id)?.retryPresentationIfNeeded()
            #endif
        }
    #endif

    #if os(Linux)
        package func validateWaylandPresentation(display: UInt, surface: UInt) throws {
            #if SAGA_RENDER && SAGA_NATIVE && canImport(SAGAVulkan) && canImport(SAGACompiler)
                try (renderBackend as? SAGANativeRenderBackend)?.validateWaylandPresentation(display: display, surface: surface)
            #endif
        }
    #endif

    #if os(Windows)
        package func pacePendingWindowPresentation(_ id: WindowID) async -> RenderPresentationMode? {
            #if SAGA_RENDER && SAGA_NATIVE && canImport(SAGAVulkan) && canImport(SAGACompiler)
                guard let window = (renderBackend as? SAGANativeRenderBackend)?.window(for: id) else {
                    return nil
                }
                let pending = await window.pacePendingPresentation()
                let mode = window.presentationMode
                return pending || mode == .uncapped ? mode : nil
            #else
                nil
            #endif
        }
    #endif

    init(renderBackend: RenderBackend) {
        self.renderBackend = renderBackend
    }

    // MARK: - RenderBackend

    public var type: RenderBackendType {
        self.renderBackend.type
    }

    /// Returns global ``RenderDevice``.
    public var renderDevice: RenderDevice {
        return self.renderBackend.renderDevice
    }

    public func createLocalRenderDevice() -> RenderDevice {
        return self.renderBackend.createLocalRenderDevice()
    }

    public func createWindow(_ windowId: WindowID, for surface: RenderSurface, size: SizeInt) throws {
        try self.renderBackend.createWindow(windowId, for: surface, size: size)
    }

    public func resizeWindow(_ windowId: WindowID, newSize: SizeInt) throws {
        try self.renderBackend.resizeWindow(windowId, newSize: newSize)
    }

    @MainActor
    public func resizeWindow(_ windowId: WindowID, newSize: SizeInt, scaleFactor: Float) throws {
        #if SAGA_WEBGPU && canImport(SAGAWebHost) && canImport(JavaScriptKit) && canImport(SAGACompiler)
            if let sagaBackend = self.renderBackend as? SAGARenderBackend {
                try sagaBackend.resizeWindow(windowId, newSize: newSize, scaleFactor: scaleFactor)
                return
            }
        #endif
        #if SAGA_RENDER && SAGA_NATIVE && (os(Windows) || os(Linux) || os(Android)) && canImport(SAGAVulkan) && canImport(SAGACompiler)
            if let sagaBackend = self.renderBackend as? SAGANativeRenderBackend {
                try sagaBackend.resizeWindow(windowId, newSize: newSize, scaleFactor: scaleFactor)
                return
            }
        #endif
        #if SAGA_METAL && canImport(SAGAMetal)
            if let sagaBackend = self.renderBackend as? SAGAMetalRenderBackend {
                try sagaBackend.resizeWindow(windowId, newSize: newSize, scaleFactor: scaleFactor)
                return
            }
        #endif

        try self.renderBackend.resizeWindow(windowId, newSize: newSize)
    }

    public func destroyWindow(_ windowId: WindowID) throws {
        try self.renderBackend.destroyWindow(windowId)
    }

    #if os(Windows) || os(Linux) || WASM
        /// Keeps the native window alive until the render backend has released its surface.
        /// Call after removing the render window with `destroyWindow`.
        @MainActor
        package func afterPendingWindowRetirement(_ completion: @escaping @MainActor @Sendable () -> Void) {
            #if SAGA_WEBGPU && canImport(SAGAWebHost) && canImport(JavaScriptKit) && canImport(SAGACompiler)
                if let saga = renderBackend as? SAGARenderBackend {
                    saga.context.queue.enqueueCleanup { await completion() }
                    return
                }
            #endif
            #if SAGA_RENDER && SAGA_NATIVE && canImport(SAGAVulkan) && canImport(SAGACompiler)
                if let saga = renderBackend as? SAGANativeRenderBackend {
                    saga.context.queue.enqueueCleanup { await completion() }
                    return
                }
            #endif
            completion()
        }
    #endif

    #if WASM && canImport(JavaScriptKit)
        @MainActor
        package func detachRetiredBrowserCanvas(_ canvas: JSObject) {
            #if SAGA_WEBGPU && canImport(SAGAWebHost) && canImport(SAGACompiler)
                (renderBackend as? SAGARenderBackend)?.detachCanvas(canvas)
            #endif
        }
    #endif

    func getRenderWindow(for windowId: WindowID) -> RenderWindow? {
        self.renderBackend.getRenderWindow(for: windowId)
    }

    public func getRenderWindows() throws -> RenderWindows {
        try self.renderBackend.getRenderWindows()
    }
}

extension RenderDevice {
    public func createUniformBuffer<T>(_: T.Type, count: Int = 1, binding: Int) -> UniformBuffer {
        self.createUniformBuffer(length: MemoryLayout<T>.stride * count, binding: binding)
    }
}

extension RenderEngine {
    #if ADA_OPENXR
    @MainActor
    package static func installImmersiveDevice(_ device: VulkanDevice) throws {
        guard unsafe shared == nil else { throw ImmersiveRenderError.rendererAlreadyRunning }
        unsafe shared = RenderEngine(renderBackend: SAGANativeRenderBackend(external: device))
    }

    @MainActor
    package static func uninstallImmersiveDevice() {
        unsafe shared = nil
    }
    #endif

    package static func setupRenderEngine(isolation: isolated (any Actor)? = #isolation) throws {
        // Guard: only the first caller creates the engine; subsequent callers (e.g. SceneView
        // subworld) reuse the existing instance so the main window registration is preserved.
        guard unsafe Self.shared == nil else {
            return
        }
        let preferredBackend = unsafe Self.configurations.preferredBackend ?? Self.defaultBackendType()
        let renderBackend: RenderBackend
        switch preferredBackend {
        case .webgpu:
            #if WASM
                #if SAGA_WEBGPU && canImport(SAGAWebHost) && canImport(JavaScriptKit) && canImport(SAGACompiler)
                    // The browser renders through SAGA when the page opened its WebGPU host (`__adaSAGAHost`).
                    guard JSObject.global.__adaSAGAHost.object != nil else {
                        throw RenderEngineSetupError.browserWebGPUBackendUnavailable
                    }
                    renderBackend = try SAGARenderBackend.createBackend()
                #else
                    throw RenderEngineSetupError.browserWebGPUBackendUnavailable
                #endif
            #else
                // Outside the browser there is no separate WebGPU backend: native rendering goes through SAGA.
                fallthrough
            #endif
        case .saga:
            #if SAGA_METAL && canImport(SAGAMetal)
                renderBackend = try SAGAMetalRenderBackend(isolation: isolation)
            #elseif SAGA_RENDER && SAGA_NATIVE && (os(Windows) || os(Linux) || os(Android)) && canImport(SAGAVulkan) && canImport(SAGACompiler)
                #if os(Windows)
                    renderBackend = try SAGANativeRenderBackend(windowsRenderer: .configured())
                #else
                    renderBackend = try SAGANativeRenderBackend()
                #endif
            #elseif METAL
                throw RenderEngineSetupError.sagaBackendUnavailable
            #else
                fallthrough
            #endif
        case .metal:
            throw RenderEngineSetupError.legacyMetalBackendUnavailable
        case .headless:
            renderBackend = HeadlessRenderBackend()
        }
        let engine = RenderEngine(renderBackend: renderBackend)
        unsafe Self.shared = engine
    }

    private static func defaultBackendType() -> RenderBackendType {
        #if SAGA_METAL && canImport(SAGAMetal)
            return .saga
        #elseif SAGA_RENDER && SAGA_NATIVE && canImport(SAGAVulkan)
            return .saga
        #elseif WASM
            #if SAGA_WEBGPU && WEBGPU_ENABLED
                return .webgpu
            #else
                return .headless
            #endif
        #elseif ADAENGINE_HEADLESS
            return .headless
        #else
            return .headless
        #endif
    }
}

private enum RenderEngineSetupError: LocalizedError {
    case browserWebGPUBackendUnavailable
    case sagaBackendUnavailable
    case legacyMetalBackendUnavailable

    var errorDescription: String? {
        switch self {
        case .browserWebGPUBackendUnavailable:
            "The browser renderer needs the SAGA WebGPU host: open the page through the web export so `__adaSAGAHost` exists."
        case .sagaBackendUnavailable:
            "This build does not include a native SAGA renderer. Use a SAGA build or select the headless renderer."
        case .legacyMetalBackendUnavailable:
            "Select SAGA to render WESL shaders through Metal."
        }
    }
}
