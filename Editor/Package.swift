// swift-tools-version: 6.2
import Foundation
import PackageDescription

// Explicit build-time opt-in. Opening a document cannot add package dependencies.
let previewPath = ProcessInfo.processInfo.environment["ADA_STUDIO_PREVIEW_PACKAGE"]
let previewPackage: [Package.Dependency] = previewPath.map { [.package(name: "StudioPreview", path: $0)] } ?? []
let previewTarget: [Target.Dependency] = previewPath == nil ? [] : [.product(name: "StudioProjectPreview", package: "StudioPreview")]
let adaEngineLocalPath = ProcessInfo.processInfo.environment["ADAENGINE_PACKAGE_PATH"] ?? ".."
let editorPackageURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let adjacentAdaMCP = editorPackageURL.appendingPathComponent("../../AdaMCP").standardizedFileURL
let adaMCPURL = ProcessInfo.processInfo.environment["ADA_MCP_LOCAL_PATH"].map {
    URL(fileURLWithPath: $0, relativeTo: editorPackageURL).standardizedFileURL
} ?? (FileManager.default.fileExists(atPath: adjacentAdaMCP.appendingPathComponent("Package.swift").path) ? adjacentAdaMCP : nil)
let isAndroidStudio = ProcessInfo.processInfo.environment["ADAEDITOR_ANDROID"] == "1"
let isAndroidMirror = isAndroidStudio && ProcessInfo.processInfo.environment["ADAEDITOR_MIRROR"] == "1"
#if os(macOS)
let isStudioInteractionHost = !isAndroidStudio && ProcessInfo.processInfo.environment["ADAEDITOR_INTERACTION_HOST"] == "1"
#else
let isStudioInteractionHost = false
#endif
#if (os(macOS) && arch(arm64)) || (os(Windows) && arch(x86_64)) || (os(Linux) && (arch(x86_64) || arch(arm64)))
#if os(Windows) || os(Linux)
// Prepared by the host's ensure_*_lore.py --package helper. The shared native
// port is retained in Tools/Lore until it can be published to the fork.
let defaultLorePackage: Package.Dependency = .package(
    name: "lore-swift", path: editorPackageURL.appendingPathComponent("../.build-tools/lore-swift-native-v1").standardizedFileURL.path
)
#else
let defaultLorePackage: Package.Dependency = .package(url: "https://github.com/AdaEngine/lore-swift.git", revision: "dfafa19b40a5c3f04478e2ba1ffe49adc3c90f64")
#endif
let lorePackage: [Package.Dependency] = [
    ProcessInfo.processInfo.environment["ADAEDITOR_LORE_PACKAGE_PATH"].map { .package(name: "lore-swift", path: $0) }
        ?? defaultLorePackage
]
let loreTarget: [Target.Dependency] = [.product(name: "Lore", package: "lore-swift", condition: .when(platforms: [.macOS, .windows, .linux]))]
#else
let lorePackage: [Package.Dependency] = []
let loreTarget: [Target.Dependency] = []
#endif
let sloppyRuntimeLocalPath = ProcessInfo.processInfo.environment["SLOPPY_RUNTIME_LOCAL_PATH"] ?? "../../Sloppy/Packages/SloppyRuntime"
let sloppyRuntimeURL = URL(fileURLWithPath: sloppyRuntimeLocalPath, relativeTo: URL(fileURLWithPath: #filePath).deletingLastPathComponent()).standardizedFileURL
// Desktop Windows has no SloppyRuntime target dependency. Resolving the mobile-only
// graph can nevertheless force an incompatible SwiftSyntax version into desktop builds.
#if os(Windows)
let hasSloppyRuntime = isAndroidStudio && FileManager.default.fileExists(atPath: sloppyRuntimeURL.appendingPathComponent("Package.swift").path)
#else
let hasSloppyRuntime = FileManager.default.fileExists(atPath: sloppyRuntimeURL.appendingPathComponent("Package.swift").path)
#endif
let sloppyRuntimePackage: [Package.Dependency] = hasSloppyRuntime
    ? [.package(name: "SloppyRuntimePortable", path: sloppyRuntimeURL.path)]
    : []
let sloppyRuntimePlatforms: [Platform] = isAndroidStudio ? [.android] : [.iOS, .visionOS]
let sloppyRuntimeTarget: [Target.Dependency] = hasSloppyRuntime
    ? [
        .product(name: "SloppyRuntime", package: "SloppyRuntimePortable", condition: .when(platforms: sloppyRuntimePlatforms)),
        .product(name: "Protocols", package: "SloppyRuntimePortable", condition: .when(platforms: sloppyRuntimePlatforms)),
    ]
    : []
// AdaMCP's dependency graph includes Git revisions, so SwiftPM requires a revision here.
let adaMCPPackage: Package.Dependency = adaMCPURL.map {
    .package(name: "AdaMCP", path: $0.path)
} ?? .package(url: "https://github.com/AdaEngine/AdaMCP.git", revision: "f6ebe0e9929f6134a585a354fac8b349dce6f043")

let gravityAOTPath = ProcessInfo.processInfo.environment["ADAENGINE_GRAVITY_PACKAGE_PATH"].flatMap {
    $0.isEmpty ? nil : $0
}
let gravityAOTPackage: [Package.Dependency] = gravityAOTPath.map { [.package(name: "gravity-lang", path: $0)] } ?? []
let gravityAOTPackageName = gravityAOTPath == nil ? "AdaEngine" : "gravity-lang"
let gravityAOTTarget: [Target.Dependency] = [
    .product(name: "GravityAOT", package: gravityAOTPackageName),
    .product(name: "CGravity", package: gravityAOTPackageName),
]

if isAndroidStudio && !hasSloppyRuntime {
    fatalError("Android Studio requires SLOPPY_RUNTIME_LOCAL_PATH pointing to Sloppy/Packages/SloppyRuntime.")
}
let windowsIconResource = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".build-tools/AdaStudio.res").path
let windowsIconLinkerSettings: [LinkerSetting] = FileManager.default.fileExists(atPath: windowsIconResource)
    ? [.unsafeFlags(["-Xlinker", windowsIconResource], .when(platforms: [.windows]))] : []

let package = Package(
    name: "AdaEditor",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v18),
        .tvOS(.v18),
        .visionOS(.v26),
        .macOS(.v15),
    ],
    products: [
        isAndroidStudio
            ? .library(name: isAndroidMirror ? "AdaMirror" : "AdaStudioMobile", type: .dynamic, targets: ["AdaEditor"])
            : .executable(name: "AdaEditor", targets: ["AdaEditor"]),
        .executable(
            name: "gravity-lsp",
            targets: ["GravityLanguageServer"]
        ),
    ],
    dependencies: [
        ProcessInfo.processInfo.environment["ADAEDITOR_SWIFTTERM_PACKAGE_PATH"].map { .package(name: "SwiftTerm", path: $0) }
            ?? .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", revision: "caa1bdd3f1396c5b0ed66121f299d1c8b42bc94c"),
        .package(url: "https://github.com/apple/swift-crypto.git", from: "4.0.0"),
        .package(name: "AdaEngine", path: adaEngineLocalPath, traits: ["default", "MeshTerrainAuthoring"]),
        .package(name: "AdaDebugging", path: "Debugging"),
        .package(name: "AdaPlayerConnect", path: "PlayerConnect"),
        adaMCPPackage,
        .package(url: "https://github.com/SpectralDragon/Yams.git", revision: "3709e2865e029167c701fc5a8189560a0d855ddf"),
        .package(url: "https://github.com/TeamSloppy/swift-acp", branch: "main"),
        .package(url: "https://github.com/swiftlang/swift-syntax", "602.0.0"..<"604.0.0"),
        .package(url: "https://github.com/tree-sitter/swift-tree-sitter", from: "0.9.0"),
        .package(url: "https://github.com/alex-pinkus/tree-sitter-swift", branch: "with-generated-files"),
    ] + sloppyRuntimePackage + gravityAOTPackage + lorePackage + previewPackage,
    targets: [
        .target(
            name: "CStudioSystem",
            linkerSettings: [
                .linkedLibrary("ntdll", .when(platforms: [.windows])),
                .linkedLibrary("ws2_32", .when(platforms: [.windows])),
                .linkedLibrary("secur32", .when(platforms: [.windows])),
                .linkedLibrary("crypt32", .when(platforms: [.windows])),
                .linkedLibrary("bcrypt", .when(platforms: [.windows])),
                .linkedLibrary("curl", .when(platforms: [.linux, .macOS])),
                .linkedLibrary("dl", .when(platforms: [.linux])),
                .linkedFramework("Security", .when(platforms: [.macOS]))
            ]
        ),
        .target(name: "CEditorTerminal", linkerSettings: [.linkedLibrary("util", .when(platforms: [.linux]))]),
        .target(name: "CAndroidStudio", dependencies: [
            .product(name: "CAndroid", package: "AdaEngine", condition: .when(platforms: [.android]))
        ]),
        .target(
            name: "GravityLanguageCore",
            dependencies: [
                .product(name: "AdaScriptCompilerCore", package: "AdaEngine")
            ]
        ),
        .target(
            name: "GravityLanguageServerProtocol",
            dependencies: [
                "GravityLanguageCore"
            ]
        ),
        .executableTarget(
            name: "GravityLanguageServer",
            dependencies: [
                "GravityLanguageServerProtocol"
            ]
        ),
        .target(
            name: "AdaPackageManifestTool",
            dependencies: [
                .product(name: "SwiftParser", package: "swift-syntax")
            ]
        ),
        .executableTarget(
            name: "AdaPackageTool",
            dependencies: [
                "AdaPackageManifestTool"
            ]
        ),
        makeEditorTarget(
            name: "AdaEditor",
            dependencies: [
                .target(name: "CStudioSystem", condition: .when(platforms: [.macOS, .windows, .linux])),
                .product(name: "AdaStudioCore", package: "AdaEngine"),
                .product(name: "AdaDebugging", package: "AdaDebugging"),
                .product(name: "AdaPlayerConnect", package: "AdaPlayerConnect"),
                .product(name: "AdaEngine", package: "AdaEngine"),
                .product(name: "AdaSpine", package: "AdaEngine"),
                .product(name: "AdaA2UI", package: "AdaEngine"),
                .product(name: "AdaEngineEmbeddable", package: "AdaEngine"),
                .product(name: "AdaMultiplayer", package: "AdaEngine"),
                .product(name: "AdaScriptCompilerCore", package: "AdaEngine"),
                .product(name: "Math", package: "AdaEngine"),
                .product(name: "AdaMCPPlugin", package: "AdaMCP", condition: .when(platforms: [.macOS, .iOS, .tvOS, .visionOS, .windows, .linux])),
                .product(name: "AdaMCPCore", package: "AdaMCP"),
                .product(name: "MCP", package: "AdaMCP"),
                .product(name: "ACP", package: "swift-acp", condition: .when(platforms: [.macOS])),
                .product(name: "ACPModel", package: "swift-acp", condition: .when(platforms: [.macOS, .windows])),
                .product(name: "SwiftParser", package: "swift-syntax"),
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftTreeSitter", package: "swift-tree-sitter"),
                .product(name: "TreeSitterSwift", package: "tree-sitter-swift"),
                "Yams",
                .product(name: "Crypto", package: "swift-crypto"),
                "AdaPackageManifestTool",
                "CEditorTerminal",
                .product(name: "SwiftTerm", package: "SwiftTerm", condition: .when(platforms: [.macOS, .iOS, .visionOS, .windows, .linux, .android])),
                "GravityLanguageCore",
                .target(name: "CAndroidStudio", condition: .when(platforms: [.android])),
            ] + sloppyRuntimeTarget + gravityAOTTarget + loreTarget + previewTarget,
            exclude: [
                "Platforms/iOS/Info.plist",
                "Platforms/macOS/Info.plist",
            ],
            resources: [
                .copy("Assets")
            ],
            swiftSettings: editorSwiftSettings,
            linkerSettings: windowsIconLinkerSettings + [.linkedLibrary("stdc++", .when(platforms: [.linux]))]
        ),
        .testTarget(
            name: "AdaEditorTests",
            dependencies: [
                .product(name: "AdaDebugging", package: "AdaDebugging"),
                .product(name: "AdaPlayerConnect", package: "AdaPlayerConnect"),
                "AdaEditor",
                .product(name: "SwiftTerm", package: "SwiftTerm", condition: .when(platforms: [.macOS, .iOS, .visionOS, .windows, .linux, .android])),
                .product(name: "AdaSpine", package: "AdaEngine"),
                .product(name: "AdaMCPCore", package: "AdaMCP"),
                .product(name: "MCP", package: "AdaMCP"),
                "AdaPackageManifestTool",
                "GravityLanguageCore",
                "GravityLanguageServerProtocol",
                .product(name: "AdaEngine", package: "AdaEngine"),
                .product(name: "AdaA2UI", package: "AdaEngine"),
                .product(name: "Math", package: "AdaEngine"),
                .product(name: "SwiftTreeSitter", package: "swift-tree-sitter"),
                .product(name: "TreeSitterSwift", package: "tree-sitter-swift"),
            ],
            exclude: [
                "Fixtures"
            ]
        ),
    ]
)

#if os(macOS)
// Only the dedicated Studio archive invocation opts into the static runtime.
// Ada Mirror stages the same SwiftPM executable from its own dependency graph.
if let path = ProcessInfo.processInfo.environment["ADA_STUDIO_TINYASR_XCFRAMEWORK"], !path.isEmpty {
    package.targets.append(.binaryTarget(name: "CTinyASR", path: path))
    package.targets.first { $0.name == "AdaEditor" }?.dependencies.append(
        .target(name: "CTinyASR", condition: .when(platforms: [.iOS]))
    )
}
if isStudioInteractionHost {
    package.products.removeAll { $0.name == "AdaEditor" }
    package.products.append(.executable(name: "adastudio-flow", targets: ["StudioInteractionHost"]))
    package.targets.append(.executableTarget(
        name: "StudioInteractionHost",
        dependencies: [
            "AdaEditor",
            "Yams",
            .product(name: "AdaEngine", package: "AdaEngine"),
            .product(name: "AdaMCPPlugin", package: "AdaMCP"),
            .product(name: "AdaMCPCore", package: "AdaMCP"),
            .product(name: "MCP", package: "AdaMCP"),
        ],
        path: "Tests/StudioInteractionHost",
        exclude: ["check_flow.py"],
        resources: [.copy("Fixtures")]
    ))
}
#endif

let editorSwiftSettings: [SwiftSetting] = [
    .define("MACOS", .when(platforms: [.macOS])),
    .define("WINDOWS", .when(platforms: [.windows])),
    .define("IOS", .when(platforms: [.iOS])),
    .define("TVOS", .when(platforms: [.tvOS])),
    .define("VISIONOS", .when(platforms: [.visionOS])),
    .define("ANDROID", .when(platforms: [.android])),
    .define("LINUX", .when(platforms: [.linux])),
    .define("DARWIN", .when(platforms: [.iOS, .macOS, .tvOS, .watchOS, .visionOS])),
    .define("METAL", .when(platforms: [.iOS, .macOS, .tvOS, .watchOS, .visionOS])),
    .define("ENABLE_DEBUG_DYLIB", .when(configuration: .debug)),
    .define("EDITOR_DEBUG", .when(configuration: .debug)),
    .define("EDITOR_MACOS", .when(platforms: [.macOS])),
    .define("EDITOR_WINDOWS", .when(platforms: [.windows])),
    .define("EDITOR_IOS", .when(platforms: [.iOS])),
    .define("EDITOR_TVOS", .when(platforms: [.tvOS])),
    .define("EDITOR_ANDROID", .when(platforms: [.android])),
    .define("EDITOR_LINUX", .when(platforms: [.linux])),
    .enableUpcomingFeature("MemberImportVisibility"),
    .strictMemorySafety(),
    .unsafeFlags(["-Xfrontend", "-validate-tbd-against-ir=none"]),
]

private func makeEditorTarget(
    name: String,
    dependencies: [Target.Dependency],
    exclude: [String],
    resources: [Resource],
    swiftSettings: [SwiftSetting],
    linkerSettings: [LinkerSetting]
) -> Target {
    if isAndroidStudio || isStudioInteractionHost {
        let settings: [SwiftSetting] = isStudioInteractionHost ? [.define("EDITOR_INTERACTION_HOST")]
            : isAndroidMirror ? [.define("ADA_MIRROR")] : swiftSettings
        return .target(name: name, dependencies: dependencies, exclude: exclude, resources: resources, swiftSettings: settings, linkerSettings: linkerSettings)
    }
    let target = Target.executableTarget(name: name, dependencies: dependencies, exclude: exclude, resources: resources, swiftSettings: swiftSettings, linkerSettings: linkerSettings)
    // Avoid resolving nested AdaUI types by mangled name on the first frame.
    target.swiftSettings = (target.swiftSettings ?? []) + [
        .unsafeFlags(
            ["-Xfrontend", "-disable-concrete-type-metadata-mangled-name-accessors"],
            .when(platforms: [.iOS], configuration: .release)
        )
    ]
    return target
}
