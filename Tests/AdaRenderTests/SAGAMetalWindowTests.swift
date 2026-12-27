#if os(macOS) && SAGA_METAL
    import AdaApp
    import AdaECS
    @testable import AdaRender
    import AdaUtils
    import AppKit
    import Foundation
    import Math
    import MetalKit
    import QuartzCore
    import Testing

    private let sagaMetalWindowSmokeEnabled = ProcessInfo.processInfo.environment["ADAENGINE_SAGA_METAL_WINDOW_SMOKE"] == "1"

    @MainActor
    @Suite(.serialized)
    struct SAGAMetalWindowTests {
        @Test(.enabled(if: sagaMetalWindowSmokeEnabled))
        func idleOnDemandWindowSkipsRenderWorldWhileSimulationContinues() async throws {
            _ = NSApplication.shared
            let view = MTKView(frame: NSRect(x: 0, y: 0, width: 64, height: 64), device: nil)
            view.isPaused = true
            let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            window.orderFrontRegardless()
            defer { window.close() }

            let backend = try SAGAMetalRenderBackend()
            let engine = RenderEngine(renderBackend: backend)
            let id = WindowID()
            try backend.createWindow(id, for: view, size: SizeInt(width: 64, height: 64))
            defer { try? backend.destroyWindow(id) }

            let app = AppWorlds(main: World(name: "On-demand frame test"))
            MainSchedulerPlugin().setup(in: app)
            app.addPlugin(RenderWorldPlugin())
            app.insertResource(PrimaryWindowId(windowId: id))
            var requests = WindowFrameRequests()
            requests.include(.primary, primary: id, onDemand: true)
            requests.requestedWindowIDs.insert(id)
            app.insertResource(requests)
            app.spawn {
                Camera(window: .primary)
                WindowRenderOnDemand()
            }
            try await app.build()
            let render = try #require(app.getSubworldBuilder(by: .renderWorld))
            render.insertResource(RenderEngineHandler(renderEngine: engine))
            render.insertResource(RenderDeviceHandler(renderDevice: engine.renderDevice))
            var simulationTicks = 0
            var renderTicks = 0
            app.gameDiagnosticsTick = { _ in simulationTicks += 1 }
            render.gameDiagnosticsTick = { _ in renderTicks += 1 }

            try await app.update()
            let surfaces = try #require(render.getResource(WindowSurfaces.self))
            for _ in 0..<4 where surfaces.windows[.primary]?.currentDrawable == nil {
                try await Task.sleep(for: .milliseconds(20))
                try await app.update()
            }
            try #require(surfaces.windows[.primary]?.currentDrawable != nil)
            requests.requestedWindowIDs.removeAll()
            app.insertResource(requests)
            let idleSimulationStart = simulationTicks
            let idleRenderStart = renderTicks
            try await app.update()
            try await app.update()
            #expect(simulationTicks == idleSimulationStart + 2)
            #expect(renderTicks == idleRenderStart)
            #expect(surfaces.windows.isEmpty)

            requests.requestedWindowIDs.insert(id)
            app.insertResource(requests)
            try await app.update()
            #expect(renderTicks == idleRenderStart + 1)
            #expect(surfaces.windows[.primary]?.currentDrawable != nil)
            await backend.context.queue.drain()
        }

        @Test(.enabled(if: sagaMetalWindowSmokeEnabled))
        func presentsAndResizesAnEngineDrawable() async throws {
            _ = NSApplication.shared
            let view = MTKView(frame: NSRect(x: 0, y: 0, width: 64, height: 64), device: nil)
            view.isPaused = true
            let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            window.orderFrontRegardless()
            defer { window.close() }

            try RenderEngine.setupRenderEngine()
            try #require(unsafe RenderEngine.shared.type == .saga, "The default renderer must be SAGA Metal.")
            let backend = try SAGAMetalRenderBackend()
            let id = WindowID()
            var feedback = 0
            var displayed: [SizeInt] = []
            let first = SizeInt(width: 64, height: 64)
            try backend.createWindow(id, for: view, size: first) { frame in
                feedback += 1
                if frame.presentedTime > 0 {
                    displayed.append(SizeInt(width: Int(frame.width), height: Int(frame.height)))
                }
            }
            let device = backend.renderDevice
            let swapchain = try #require(device.createSwapchain(from: id))
            let sampler = device.createSampler(from: SamplerDescriptor())

            func submitFrame(_ size: SizeInt) async throws {
                let previousFeedback = feedback
                let drawable = try #require(swapchain.getNextDrawable(device))
                let texture = Texture2D(gpuTexture: drawable.texture, sampler: sampler, size: size)
                let commands = device.createCommandQueue().makeCommandBuffer()
                let pass = commands.beginRenderPass(RenderPassDescriptor(colorAttachments: [
                    .init(
                        texture: texture,
                        operation: .init(loadAction: .clear, storeAction: .store),
                        clearColor: Color(red: 0.25, green: 0.5, blue: 0.75)
                    )
                ]))
                pass.endRenderPass()
                commands.commit()
                try drawable.present()
                let image = try #require(try await device.readImage(from: texture))
                let pixel = image.getPixel(x: image.width / 2, y: image.height / 2)
                #expect(abs(pixel.red - 0.25) < 0.02)
                #expect(abs(pixel.green - 0.5) < 0.02)
                #expect(abs(pixel.blue - 0.75) < 0.02)
                for _ in 0..<50 where feedback == previousFeedback {
                    try await Task.sleep(for: .milliseconds(20))
                }
            }

            func present(_ size: SizeInt) async throws {
                // WindowServer can discard the first frame while a new window or drawable size is being shown.
                for _ in 0..<4 where displayed.last != size {
                    try await submitFrame(size)
                }
                #expect(displayed.last == size, "No frame of size \(size) reached a display.")
            }

            try backend.resizeWindow(id, newSize: first, scaleFactor: 1)
            try await present(first)
            let second = SizeInt(width: 96, height: 72)
            window.setContentSize(NSSize(width: second.width, height: second.height))
            try backend.resizeWindow(id, newSize: second, scaleFactor: 1)
            try await present(second)
            try backend.destroyWindow(id)
            await backend.context.queue.drain()
            #expect(swapchain.getNextDrawable(device) == nil)
            #expect(backend.context.errorLog.all.isEmpty, "\(backend.context.errorLog.all)")
        }

        @Test(.enabled(if: sagaMetalWindowSmokeEnabled))
        func synchronizedWindowsPresentDuringPeerResizeAndClose() async throws {
            _ = NSApplication.shared
            let screen = try #require(NSScreen.main)
            let origin = screen.visibleFrame.origin
            let originalSize = SizeInt(width: 320, height: 180)
            let resized = SizeInt(width: 368, height: 208)
            let backend = try SAGAMetalRenderBackend()
            let first = try makeLoadedWindow(backend, origin: NSPoint(x: origin.x + 24, y: origin.y + 48), size: originalSize)
            defer {
                try? backend.destroyWindow(first.id)
                first.host.close()
            }
            let peer = try makeLoadedWindow(backend, origin: NSPoint(x: origin.x + 432, y: origin.y + 48), size: originalSize)
            defer {
                try? backend.destroyWindow(peer.id)
                peer.host.close()
            }
            let device = backend.renderDevice
            let sampler = device.createSampler(from: SamplerDescriptor())

            func submitLoad(_ window: LoadedWindow) throws -> Bool {
                guard let drawable = window.swapchain.getNextDrawable(device) else {
                    return false
                }
                let size = drawable.texture.size
                let target = Texture2D(gpuTexture: drawable.texture, sampler: sampler, size: size)
                let commands = device.createCommandQueue().makeCommandBuffer()
                for pass in 0..<24 {
                    commands.beginRenderPass(RenderPassDescriptor(colorAttachments: [
                        .init(texture: target, operation: .init(loadAction: .clear, storeAction: .store), clearColor: pass.isMultiple(of: 2) ? .red : .blue)
                    ])).endRenderPass()
                }
                commands.commit()
                try drawable.present()
                return true
            }

            func submitBothBackbuffers(_ window: LoadedWindow) throws {
                try #require(try submitLoad(window))
                try #require(try submitLoad(window))
                #expect(window.swapchain.getNextDrawable(device) == nil)
            }

            func renderUntil(_ windows: [LoadedWindow], condition: () -> Bool) async throws {
                for _ in 0..<120 where !condition() {
                    for window in windows {
                        _ = try submitLoad(window)
                    }
                    try await Task.sleep(for: .milliseconds(8))
                }
            }

            try await renderUntil([first, peer]) { first.frames.sizes.count >= 4 && peer.frames.sizes.count >= 4 }
            try #require(first.frames.sizes.count >= 4 && peer.frames.sizes.count >= 4, "Both windows must present under load")
            await backend.context.queue.drain()

            let beforeResize = peer.frames.sizes.count
            try submitBothBackbuffers(first)
            first.host.setContentSize(NSSize(width: resized.width, height: resized.height))
            try backend.resizeWindow(first.id, newSize: resized, scaleFactor: 1)
            try await renderUntil([first, peer]) { first.frames.sizes.contains(resized) && peer.frames.sizes.count >= beforeResize + 4 }
            #expect(first.frames.sizes.contains(resized), "The resized window must reach the display")
            #expect(first.layer.maximumDrawableCount == 3)
            #expect(peer.frames.sizes.count >= beforeResize + 4, "The peer must keep presenting during resize")
            await backend.context.queue.drain()

            try submitBothBackbuffers(first)
            try submitBothBackbuffers(peer)
            let beforeClose = peer.frames.sizes.count
            try backend.destroyWindow(first.id)
            first.host.close()
            #expect(first.swapchain.getNextDrawable(device) == nil)
            try await renderUntil([peer]) { peer.frames.sizes.count >= beforeClose + 6 }
            #expect(peer.frames.sizes.count >= beforeClose + 6, "The peer must keep presenting after close")
            await backend.context.queue.drain()
            #expect(first.layer.device == nil)
            #expect(first.layer.maximumDrawableCount == 2)
            #expect(peer.layer.maximumDrawableCount == 3)
            #expect(backend.context.errorLog.all.isEmpty, "\(backend.context.errorLog.all)")

            try backend.destroyWindow(peer.id)
            await backend.context.queue.drain()
            #expect(peer.layer.device == nil)
            #expect(peer.layer.maximumDrawableCount == 2)
        }

        @MainActor
        private final class DisplayedFrames {
            var sizes: [SizeInt] = []
        }

        private struct LoadedWindow {
            let id: WindowID
            let host: NSWindow
            let layer: CAMetalLayer
            let swapchain: any Swapchain
            let frames: DisplayedFrames
        }

        private func makeLoadedWindow(_ backend: SAGAMetalRenderBackend, origin: NSPoint, size: SizeInt) throws -> LoadedWindow {
            let rect = NSRect(origin: origin, size: NSSize(width: size.width, height: size.height))
            let view = MTKView(frame: rect, device: nil)
            view.isPaused = true
            let host = NSWindow(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: false)
            host.isReleasedWhenClosed = false
            host.contentView = view
            host.orderFrontRegardless()
            let id = WindowID()
            do {
                let layer = try #require(view.layer as? CAMetalLayer)
                layer.maximumDrawableCount = 2
                let frames = DisplayedFrames()
                let mode = unsafe RenderEngine.presentationMode
                defer { unsafe RenderEngine.presentationMode = mode }
                unsafe RenderEngine.presentationMode = .synchronized
                try backend.createWindow(id, for: view, size: size) { frame in
                    if frame.presentedTime > 0 {
                        frames.sizes.append(SizeInt(width: Int(frame.width), height: Int(frame.height)))
                    }
                }
                try backend.resizeWindow(id, newSize: size, scaleFactor: 1)
                let swapchain = try #require(backend.renderDevice.createSwapchain(from: id))
                #expect(layer.maximumDrawableCount == 3)
                return LoadedWindow(id: id, host: host, layer: layer, swapchain: swapchain, frames: frames)
            } catch {
                try? backend.destroyWindow(id)
                host.close()
                throw error
            }
        }
    }
#endif
