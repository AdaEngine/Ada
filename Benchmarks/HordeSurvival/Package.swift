// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "HordeSurvival",
    platforms: [.macOS(.v26)],
    dependencies: [.package(name: "AdaEngine", path: "../..")],
    targets: [
        .executableTarget(name: "HordeSurvival", dependencies: ["HordeKit"], path: "Sources/Launcher"),
        .target(
            name: "HordeKit",
            dependencies: [
                .product(name: "AdaEngine", package: "AdaEngine")
            ],
            path: "Sources/HordeSurvival"
        ),
        .testTarget(name: "HordeTests", dependencies: ["HordeKit"])
    ]
)
