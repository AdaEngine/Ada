// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Perihelion",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(
            name: "Perihelion",
            dependencies: [
                .product(name: "AdaEngine", package: "AdaEngine"),
                .product(name: "AdaRender", package: "AdaEngine"),
                .product(name: "Math", package: "AdaEngine"),
            ],
            swiftSettings: [.enableUpcomingFeature("MemberImportVisibility"), .strictMemorySafety()]
        )
    ]
)
