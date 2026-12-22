// swift-tools-version: 6.2
import PackageDescription

// Studio repairs literal machine-local paths on open. This package travels with the checkout.
let engineRoot = "../.."

let package = Package(
    name: "StormPass",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "AdaEngine", path: engineRoot)],
    targets: [
        .executableTarget(
            name: "StormPass",
            dependencies: ["StormPassScene", .product(name: "AdaEngine", package: "AdaEngine")],
            path: "Sources/Player"
        ),
        .target(
            name: "StormPassScene",
            dependencies: [
                .product(name: "AdaEngine", package: "AdaEngine"),
                .product(name: "AdaPlatform", package: "AdaEngine"),
                .product(name: "AdaRender", package: "AdaEngine"),
                .product(name: "AdaUI", package: "AdaEngine"),
                .product(name: "Math", package: "AdaEngine"),
            ],
            path: "Sources/StormPass",
            resources: [.copy("Scans")],
            swiftSettings: [.enableUpcomingFeature("MemberImportVisibility"), .strictMemorySafety()]
        ),
        .testTarget(name: "StormPassTests", dependencies: ["StormPassScene"])
    ]
)
