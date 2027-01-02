//
//  DefaultAppWindow.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 16.12.2025.
//

import AdaApp
import Foundation

/// Create an empty window scene with attached ``DefaultPlugins``.
public struct DefaultAppWindow: AppScene {
    /// The file path to use for the `AssetsPlugin`.
    let filePath: StaticString
    let assetBundle: Bundle?
    var configurePlugins: @Sendable (DefaultPlugins) -> DefaultPlugins = { $0 }

    public var body: some AppScene {
        EmptyWindow()
            .transformAppWorlds { world in
                world.insertPlugin(
                    configurePlugins(DefaultPlugins(filePath: filePath, assetBundle: assetBundle)),
                    after: MainSchedulerPlugin.self
                )
                #if os(macOS) || os(Windows) || os(Linux)
                    if ProcessInfo.processInfo.environment["ADAENGINE_DIAGNOSTICS_OVERLAY"] == "1" {
                        world.addPlugin(GameDiagnosticsPlugin())
                    }
                #endif
            }
    }

    /// - Parameter filePath: The file path to use for the `AssetsPlugin`.
    public init(filePath: StaticString = #filePath, assetBundle: Bundle? = nil) {
        self.filePath = filePath
        self.assetBundle = assetBundle
    }
}
