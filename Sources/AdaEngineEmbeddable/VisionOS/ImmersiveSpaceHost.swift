#if os(visionOS)
    @_spi(Internal) import AdaApp
    import AdaEngine
    import CompositorServices
    import SwiftUI

    @available(visionOS 26.0, *)
    extension ImmersiveScene {
        /// Register the declaration in a SwiftUI App. Each opening has its own world.
        public var visionOSScene: some SwiftUI.Scene {
            visionOSScene { error in
                RuntimeLogStore.shared.append(level: "error", label: "ImmersiveSpace", message: String(describing: error))
            }
        }

        public func visionOSScene(onFailure: @escaping @MainActor @Sendable (Error) -> Void) -> some SwiftUI.Scene {
            let declaration = space
            let style: any SwiftUI.ImmersionStyle = declaration.style == .mixed ? .mixed : .full
            return SwiftUI.ImmersiveSpace(id: declaration.id) {
                CompositorLayer(configuration: ImmersiveLayerConfiguration()) { layer in
                    Task { @MainActor in
                        let renderer = AdaImmersiveRenderer(layerRenderer: layer, assetBundle: .main) { app in
                            app.addPlugin(SpatialUIPlugin())
                        }
                        renderer.preservesPassthrough = declaration.style == .mixed
                        let session = SpatialSession(declaration.makeView(), in: renderer.world)
                        renderer.spatialSession = session
                        defer { renderer.appWorlds.withExecutionContext { session.stop() } }
                        do {
                            try await renderer.run()
                        } catch is CancellationError {
                            return
                        } catch {
                            if layer.state != .invalidated { onFailure(error) }
                        }
                    }
                }
            }
            .immersionStyle(selection: .constant(style), in: .mixed, .full)
        }
    }
#endif
