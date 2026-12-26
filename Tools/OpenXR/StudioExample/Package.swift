// swift-tools-version: 6.2
import Foundation
import PackageDescription

let immersive = ProcessInfo.processInfo.environment["ADAENGINE_OPENXR"] == "1"
let engine: [Target.Dependency] = [.product(name: "AdaEngine", package: "AdaEngine")]
let xr: [Target.Dependency] = [.product(name: "AdaOpenXR", package: "AdaEngine")]
let package = Package(
    name: "VRGame",
    products: [.executable(name: "VRGame", targets: ["VRGame"])],
    dependencies: [.package(name: "AdaEngine", path: ProcessInfo.processInfo.environment["ADAENGINE_PACKAGE_PATH"] ?? "../../..")],
    targets: [.executableTarget(name: "VRGame", dependencies: engine + (immersive ? xr : []))]
)
