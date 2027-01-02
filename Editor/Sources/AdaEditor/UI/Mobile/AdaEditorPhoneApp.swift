@_spi(AdaEngine) import AdaEngine

#if os(iOS) || os(Android)
    import Foundation
    #if os(iOS)
        import UIKit
    #endif
    #if DEBUG && !os(Android) && canImport(AdaMCPPlugin)
        import AdaMCPPlugin
    #endif

    struct AdaEditorPhoneApp: App {
        var body: some AppScene {
            WindowGroup(content: {
                MobileEditorRootView()
                    .theme(.adaEditor)
                    .ignoresSafeArea([.horizontal, .bottom])
            }, assetBundle: mobileAssetBundle)
            #if os(iOS)
            // Studio composites a finished game texture. Present its 2D window
            // directly instead of scaling the entire interface a second time.
            .nativeWindowResolution(UIDevice.current.userInterfaceIdiom == .phone)
            #endif
            #if os(Android)
            // Only the 2D UI camera renders in the host. Project viewports install
            // their own 3D plugins, whose shaders would block Android's focus event.
            .configureDefaultPlugins {
                $0.disable(Core3DPlugin.self).set(ScenePlugin(includesModel3D: false))
            }
            #endif
            .windowMode(.windowed)
            .windowTitle("Ada Studio")
            .addPlugins(MobileEditorFramePacingPlugin())
            #if DEBUG && !os(Android) && canImport(AdaMCPPlugin)
                .addPlugins(MCPPlugin(configuration: .init(
                    enableHTTP: CommandLine.arguments.contains { $0.hasPrefix("--mcp-port=") },
                    enableStdio: false,
                    host: EditorMCPServerAddress.host,
                    port: EditorMCPServerAddress.port,
                    endpoint: EditorMCPServerAddress.endpoint,
                    serverName: "Ada Studio Mobile",
                    reflectNativeComponents: CommandLine.arguments.contains("--mcp-reflect-native-components")
                )))
            #endif
        }

        private var mobileAssetBundle: Bundle? {
            #if os(Android)
            .editor
            #else
            nil
            #endif
        }
    }
#endif

struct MobileEditorFramePacingPlugin: Plugin {
    static let target = 120

    // Only the fullscreen player opts in. SceneView checks the live cameras,
    // including nested instances and the cameras of newly loaded levels.
    static func playback(
        for idiom: UserInterfaceIdiom,
        uses3D: Bool,
        rendering: AdaProjectRenderingSettings
    ) -> SceneViewPerspectivePlayback? {
        guard idiom == .phone, uses3D, rendering.upscaling == nil else {
            return nil
        }
        return SceneViewPerspectivePlayback(maximumScale: 1.5, queueDepth: 2)
    }

    func setup(in app: borrowing AppWorlds) {
        var pacing = ApplicationFramePacing.adaptiveUI()
        #if !os(Android)
        // Request the full interactive rate. Display, idle and thermal limits
        // still clamp both ends of the range when UIKit resolves it.
        pacing.maximumFramesPerSecond = Self.target
        pacing.minimumFramesPerSecond = Self.target
        #endif
        app.insertResource(pacing)
    }
}
