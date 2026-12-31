@_spi(AdaEngine) import AdaEngine

#if os(iOS) || os(Android)
    import Foundation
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
