//
//  RenderSurface.swift
//  AdaEngine
//
//  Created by v.prusakov on 9/10/21.
//

import AdaUtils

#if WASM && canImport(JavaScriptKit)
    import JavaScriptKit
#endif

/// A protocol that defines a render surface.
/// Wrap platform specific view to render surface.
@MainActor
public protocol RenderSurface {
    var scaleFactor: Float { get }
    var prefferedPixelFormat: PixelFormat { get }
}

#if os(Linux)
    /// An Xlib window whose owner keeps the display and window alive until rendering finishes.
    @MainActor
    public protocol LinuxXlibRenderSurface: RenderSurface {
        var xlibDisplay: UnsafeMutableRawPointer { get }
        var xlibWindow: UInt64 { get }
        var xlibWindowLifetime: any Sendable { get }
    }

    @MainActor
    package protocol LinuxWaylandRenderSurface: RenderSurface {
        var display: UInt { get }
        var surface: UInt { get }
        var nativeLifetime: any Sendable { get }
        var canAcquireDrawable: @Sendable () -> Bool { get }
        var preparePresentation: @Sendable () -> Bool { get }
        var cancelPresentation: @Sendable () -> Void { get }
        var attachmentFailed: @MainActor @Sendable (any Error) -> Void { get }
    }
#endif

#if WASM && canImport(JavaScriptKit)
    @MainActor
    public protocol BrowserCanvasRenderSurface: RenderSurface {
        var canvas: JSObject { get }
    }
#endif

#if canImport(MetalKit)
    import MetalKit
    #if canImport(AppKit)
        import AppKit
    #endif

    extension MTKView: RenderSurface {
        public var scaleFactor: Float {
            #if canImport(AppKit)
                return unsafe Float(appKitBackingScaleFactor(for: self.window))
            #elseif os(visionOS)
                return Float(contentScaleFactor)
            #elseif canImport(UIKit)
                return Float(self.window?.screen.scale ?? UIScreen.main.scale)
            #else
                return 1
            #endif
        }

        public var prefferedPixelFormat: PixelFormat {
            switch colorPixelFormat {
            case .bgra8Unorm: .bgra8
            case .bgra8Unorm_srgb: .bgra8_srgb
            case .rgba8Unorm, .rgba8Uint: .rgba8
            case .rgba16Float: .rgba_16f
            case .rgba32Float: .rgba_32f
            case .depth32Float: .depth_32f
            case .depth32Float_stencil8: .depth_32f_stencil8
            default: fatalError("Unsupported pixel format: \(colorPixelFormat)")
            }
        }
    }

    #if canImport(AppKit)
        @MainActor
        private func appKitBackingScaleFactor(for window: NSWindow?) -> CGFloat {
            guard let window else {
                return NSScreen.main?.backingScaleFactor ?? NSScreen.screens.first?.backingScaleFactor ?? 1
            }

            return window.screen?.backingScaleFactor
                ?? appKitScreen(containing: window.frame)?.backingScaleFactor
                ?? window.backingScaleFactor
        }

        private func appKitScreen(containing windowFrame: NSRect) -> NSScreen? {
            let screens = NSScreen.screens
            guard !screens.isEmpty else {
                return nil
            }

            let bestMatch =
                screens
                .map { screen in (screen, screen.frame.intersectionArea(with: windowFrame)) }
                .max { lhs, rhs in lhs.1 < rhs.1 }

            guard let bestMatch, bestMatch.1 > 0 else {
                return nil
            }

            return bestMatch.0
        }

        extension NSRect {
            func intersectionArea(with rect: NSRect) -> CGFloat {
                let intersection = self.intersection(rect)
                guard !intersection.isNull, !intersection.isEmpty else {
                    return 0
                }

                return intersection.width * intersection.height
            }
        }
    #endif

#endif

#if os(Android)
    /// Android native window retained for the lifetime of its GPU surface.
    @MainActor
    public protocol AndroidNativeWindowRenderSurface: RenderSurface {
        var nativeWindow: UnsafeMutableRawPointer { get }
        var nativeWindowLifetime: any Sendable { get }
    }
#endif

#if os(Windows)
    import WinSDK

    /// Windows-specific render surface implementation.
    /// This wraps a Win32 window handle for use with the rendering system.
    @safe
    public final class WindowsSurface: RenderSurface {
        public let windowId: WindowID
        public let windowHwnd: UnsafeMutableRawPointer

        public var scaleFactor: Float {
            let hwnd = windowHwnd.assumingMemoryBound(to: HWND__.self)
            let dpi = unsafe GetDpiForWindow(hwnd)
            guard dpi > 0 else {
                return 1
            }
            return max(Float(dpi) / 96.0, 1)
        }
        public var prefferedPixelFormat: PixelFormat { .bgra8 }

        public init(windowId: WindowID, windowHwnd: UnsafeMutableRawPointer) {
            self.windowId = windowId
            unsafe self.windowHwnd = unsafe windowHwnd
        }
    }
#endif
