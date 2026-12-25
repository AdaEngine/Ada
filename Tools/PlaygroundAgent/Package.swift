// swift-tools-version: 6.2
import Foundation
import PackageDescription

let root = ProcessInfo.processInfo.environment["ADA_SLOPPY_ROOT"] ?? "../../../Sloppy"
let package = Package(
    name: "PlaygroundAgent",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: root + "/Packages/SloppyRuntime"),
        .package(path: root + "/Vendor/AnyLanguageModel")
    ],
    targets: [
        .executableTarget(
            name: "PlaygroundAgent",
            dependencies: [
                .product(name: "SloppyRuntime", package: "SloppyRuntime"),
                .product(name: "AgentRuntime", package: "SloppyRuntime"),
                .product(name: "Protocols", package: "SloppyRuntime"),
                .product(name: "PluginSDK", package: "SloppyRuntime"),
                .product(name: "AnyLanguageModel", package: "AnyLanguageModel")
            ]
        )
    ]
)
