// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import CompilerPluginSupport
import Foundation
import PackageDescription

#if canImport(AppleProductTypes)
import AppleProductTypes
#endif

let enabledEnvironmentValues: Set<String> = ["1", "true", "yes", "on"]
let isHeadlessCIEnabled = ProcessInfo.processInfo.environment["ADAENGINE_HEADLESS"]
    .map { enabledEnvironmentValues.contains($0.lowercased()) } == true

let isAndroidBuildEnabled = ProcessInfo.processInfo.environment["ADAENGINE_ANDROID"] == "1"
let validatesContributorSwiftContexts = ProcessInfo.processInfo.environment["ADAENGINE_CONTRIBUTOR_SWIFT_CONTEXTS"] == "1"
let enginePackageDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let sagaCheckoutPath: String? = {
    if let overridePath = ProcessInfo.processInfo.environment["ADAENGINE_SAGA_PACKAGE_PATH"], !overridePath.isEmpty {
        return overridePath
    }

    struct SDKManifest: Decodable {
        let schemaVersion: Int
        let engine: String
        let saga: String?
    }

    let sdkDirectory = enginePackageDirectory.deletingLastPathComponent()
    guard let data = try? Data(contentsOf: sdkDirectory.appendingPathComponent("sdk.json")),
          let manifest = try? JSONDecoder().decode(SDKManifest.self, from: data),
          manifest.schemaVersion == 1, manifest.engine == enginePackageDirectory.lastPathComponent,
          manifest.saga == "SAGA" else {
        return nil
    }
    return sdkDirectory.appendingPathComponent("SAGA").path
}()

#if os(macOS) || os(Linux)
let isECSBenchmarkEnabled = ProcessInfo.processInfo.environment["ADAENGINE_BENCHMARKS"] == "1"
#else
let isECSBenchmarkEnabled = false
#endif

let isWebExportEnabled: Bool = {
    let webExportValue = ProcessInfo.processInfo.environment["ADAENGINE_WEB_EXPORT"]?.lowercased()
    return webExportValue.map(enabledEnvironmentValues.contains) == true
}()

// Windows, Linux and Android render through SAGA Vulkan. Apple platforms render through SAGA Metal.
// Browser exports use the SAGA WebGPU host.
#if os(macOS)
let isSAGANativeEnabled = isAndroidBuildEnabled && !isWebExportEnabled && !isHeadlessCIEnabled
#else
let isSAGANativeEnabled = !isWebExportEnabled && !isHeadlessCIEnabled
#endif
#if os(macOS)
let isSAGAMetalEnabled = !isWebExportEnabled && !isAndroidBuildEnabled && !isSAGANativeEnabled && !isHeadlessCIEnabled
#else
let isSAGAMetalEnabled = false
#endif

#if os(Windows)
let isSAGAD3D12Enabled = isSAGANativeEnabled && ProcessInfo.processInfo.environment["ADAENGINE_ENABLE_D3D12"] == "1"
#else
let isSAGAD3D12Enabled = false
#endif

let isSAGAMetalNativePassEnabled = isSAGAMetalEnabled

// Local compiler development can override the checked-in, patched AdaScript runtime.
let gravityDevelopmentPath = ProcessInfo.processInfo.environment["ADAENGINE_GRAVITY_PACKAGE_PATH"].flatMap {
    $0.isEmpty ? nil : $0
}
let madoDevelopmentPath = ProcessInfo.processInfo.environment["ADAENGINE_MADO_PACKAGE_PATH"]
let madoWindowPlatforms: [Platform] = [.windows, .linux, .android, .wasi]

func gravityTarget(_ name: String) -> Target.Dependency {
    gravityDevelopmentPath == nil ? .target(name: name) : .product(name: name, package: "gravity-lang")
}

#if canImport(Darwin)
import Darwin.C

/// Only xcode can import AppleProductTypes and we can use it as checker
let isWGPUEnabled = isWebExportEnabled

#else

#if os(Linux)
import Glibc
#endif

#if os(Windows)
import WinSDK
#endif

let isWGPUEnabled = isWebExportEnabled
#endif

extension String {
    static let wgpuTrait = "WGPU_ENABLED"
}

let applePlatforms: [Platform] = [.iOS, .macOS, .tvOS, .watchOS, .visionOS]
let metalPlatforms: [Platform] = [.iOS, .macOS, .tvOS, .visionOS]
let sagaMetalPlatforms = isSAGAMetalEnabled ? metalPlatforms : []

var products: [Product] = [
    // Public runtime modules used by independently packaged examples.
    .library(name: "AdaAssets", targets: ["AdaAssets"]),
    .library(name: "AdaPlatform", targets: ["AdaPlatform"]),
    .library(name: "AdaInput", targets: ["AdaInput"]),
    .library(name: "AdaSpineRuntime", targets: ["AdaSpineRuntime"]),
    .library(name: "AdaNavigation", targets: ["AdaNavigation"]),
    .library(name: "AdaNavigationBaking", targets: ["AdaNavigationBaking"]),
    .library(name: "AdaStudioCore", targets: ["AdaStudioCore"]),
    .library(name: "AdaSpine", targets: ["AdaSpine"]),
    .library(name: "CAndroid", targets: ["CAndroid"]),
    .executable(name: "AdaWebPlayer", targets: ["AdaWebPlayer"]),
    .executable(name: "AdaWebPlayerPackager", targets: ["AdaWebPlayerPackager"]),
    .executable(name: "AdaScriptTest", targets: ["AdaScriptTest"]),
    .library(name: "AdaUIDescription", targets: ["AdaUIDescription"]),
    .library(name: "AdaA2UI", targets: ["AdaA2UI"]),
    .library(
        name: "AdaEngine",
        targets: ["AdaEngine"]
    ),
    .library(
        name: "AdaApp",
        targets: ["AdaApp"]
    ),
    .library(
        name: "AdaECS",
        targets: ["AdaECS"]
    ),
    .library(
        name: "AdaMultiplayer",
        targets: ["AdaMultiplayer"]
    ),
    .library(
        name: "AdaScripting",
        targets: ["AdaScripting"]
    ),
    .library(
        name: "AdaScriptCompilerCore",
        targets: ["AdaScriptCompilerCore"]
    ),
    .library(
        name: "AdaUI",
        targets: ["AdaUI"]
    ),
    .library(
        name: "AdaRender",
        targets: ["AdaRender"]
    ),
    .library(
        name: "AdaScene",
        targets: ["AdaScene"]
    ),
    .library(name: "AdaCorePipelines", targets: ["AdaCorePipelines"]),
    .library(name: "AdaTilemap", targets: ["AdaTilemap"]),
    .library(
        name: "AdaSprite",
        targets: ["AdaSprite"]
    ),
    .library(
        name: "AdaText",
        targets: ["AdaText"]
    ),
    .library(
        name: "AdaTransform",
        targets: ["AdaTransform"]
    ),
    .library(
        name: "AdaUtils",
        targets: ["AdaUtils"]
    ),
    .library(
        name: "Math",
        targets: ["Math"]
    ),
    .library(name: "AdaGeometry", targets: ["AdaGeometry"]),
    .library(
        name: "AdaAnimation",
        targets: ["AdaAnimation"]
    ),
    .library(
        name: "AdaEngineEmbeddable",
        targets: ["AdaEngineEmbeddable"]
    ),
    .library(
        name: "AdaWeb",
        targets: ["AdaWeb"]
    ),
    .executable(
        name: "TextureAtlasBuilderTool",
        targets: ["TextureAtlasBuilderTool"]
    ),
    .plugin(name: "TextureAtlasBuildPlugin", targets: [
        "TextureAtlasBuildPlugin"
    ]),
    .plugin(name: "TextureAtlasCommandPlugin", targets: [
        "TextureAtlasCommandPlugin"
    ]),
    .plugin(name: "AdaScriptBuildPlugin", targets: [
        "AdaScriptBuildPlugin"
    ])
]

// MARK: - Targets

// MARK: Editor Target

var commonPlugins: [Target.PluginUsage] = []
let shouldSkipSwiftLint = ProcessInfo.processInfo.environment["ADAENGINE_SKIP_SWIFTLINT"] == "1"

#if os(macOS) || os(Linux)
if !isWebExportEnabled && !isAndroidBuildEnabled && !shouldSkipSwiftLint {
    commonPlugins.append(
        .plugin(name: "SwiftLintBuildToolPlugin", package: "SwiftLintPlugins")
    )
}
#endif

var swiftSettings: [SwiftSetting] = [
    .define("MACOS", .when(platforms: [.macOS])),
    .define("WINDOWS", .when(platforms: [.windows])),
    .define("IOS", .when(platforms: [.iOS])),
    .define("TVOS", .when(platforms: [.tvOS])),
    .define("VISIONOS", .when(platforms: [.visionOS])),
    .define("ANDROID", .when(platforms: [.android])),
    .define("LINUX", .when(platforms: [.linux])),
    .define("DARWIN", .when(platforms: applePlatforms)),
    .define("METAL", .when(platforms: metalPlatforms)),
    .define("WEBGPU_ENABLED", .when(traits: [.wgpuTrait])),
    .define("WASM", .when(platforms: [.wasi])),
    .define("BROWSER", .when(platforms: [.wasi])),
    .define("ENABLE_DEBUG_DYLIB", .when(configuration: .debug)),
    .define("ENABLE_RUN_IN_CONCURRENCY", .when(platforms: [.windows, .wasi, .android, .linux])),
    .enableUpcomingFeature("MemberImportVisibility"),
    .strictMemorySafety(),
    .unsafeFlags(["-Xfrontend", "-validate-tbd-against-ir=none"]),
]

if isHeadlessCIEnabled {
    swiftSettings.append(.define("ADAENGINE_HEADLESS"))
}

let wasmExecutableLinkerSettings: [LinkerSetting] = [
    .unsafeFlags([
        "-Xclang-linker",
        "-mexec-model=reactor",
        "-Xlinker",
        "--export-if-defined=main",
        "-Xlinker",
        "--export-if-defined=__main_argc_argv"
    ], .when(platforms: [.wasi])),
    // Debug builds use more stack while constructing the renderer and its shader pipelines.
    .unsafeFlags(["-Xlinker", "-z", "-Xlinker", "stack-size=4194304"], .when(platforms: [.wasi], configuration: .debug))
]

// MARK: Ada Engine SDK

// AdaScriptBuildPlugin reads the destination's evaluated settings from the AdaEngine target.
let adaEngineSwiftSettings = swiftSettings + [
    .define("ADASCRIPT_BUILD_DEBUG", .when(configuration: .debug)),
    .define("ADASCRIPT_BUILD_RELEASE", .when(configuration: .release)),
    .define("WATCHOS", .when(platforms: [.watchOS])),
]

var adaEngineDependencies: [Target.Dependency] = [
    "Math",
    .product(name: "Collections", package: "swift-collections"),
    .product(name: "BitCollections", package: "swift-collections"),
    "AdaApp",
    "AdaECS",
    "AdaAnimation",
    "AdaUI",
    "AdaEngineMacros",
    "AdaAssets",
    "AdaGeometry",
    "AdaPlatform",
    "AdaAudio",
    "AdaCorePipelines",
    "AdaTransform",
    "AdaRender",
    "AdaText",
    "AdaInput",
    "AdaNavigation",
    "AdaScene",
    "AdaScripting",
    "AdaSprite",
    "AdaTilemap",
    "AdaPhysics",
    "AdaSpatial"
]

let nativeShaderPlatforms: [Platform] = applePlatforms + [.linux, .windows, .android]
let weslCompilerPlatforms = isWebExportEnabled ? nativeShaderPlatforms : nativeShaderPlatforms + [.wasi]

var adaRenderDependencies: [Target.Dependency] = [
    .target(name: "CAndroid", condition: .when(platforms: [.android])),
    "AdaApp",
    "AdaECS",
    "AdaAssets",
    "AdaTransform",
    "Math",
    "libpng",
    "CImageDecoder",
    .target(
        name: "AdaWGSLCompiler",
        condition: .when(platforms: weslCompilerPlatforms)
    ),
    .product(
        name: "JavaScriptKit",
        package: "JavaScriptKit",
        condition: .when(platforms: [.wasi])
    ),
]

if isWebExportEnabled {
    // Browser rendering runs through SAGA (see Documentation/Designs/saga-migration.md).
    adaRenderDependencies.append(.product(name: "SAGAWebHost", package: "SAGA", condition: .when(platforms: [.wasi])))
    adaRenderDependencies.append(.product(name: "SAGAWebGPU", package: "SAGA", condition: .when(platforms: [.wasi])))
    adaRenderDependencies.append(.product(name: "SAGA", package: "SAGA", condition: .when(platforms: [.wasi])))
    adaRenderDependencies.append(.product(name: "SAGACompiler", package: "SAGA", condition: .when(platforms: [.wasi])))
    swiftSettings.append(.define("SAGA_WEBGPU", .when(platforms: [.wasi])))
    swiftSettings.append(.define("SAGA_RENDER", .when(platforms: [.wasi])))
}
// Native SAGA renderer (Vulkan on Windows, Linux, and Android).
if isSAGANativeEnabled {
    for product in ["SAGA", "SAGACompiler", "SAGAVulkan"] {
        adaRenderDependencies.append(.product(name: product, package: "SAGA", condition: .when(platforms: [.windows, .linux, .android])))
    }
    swiftSettings.append(.define("SAGA_RENDER", .when(platforms: [.windows, .linux, .android])))
    swiftSettings.append(.define("SAGA_NATIVE", .when(platforms: [.windows, .linux, .android])))
}
if isSAGAD3D12Enabled {
    adaRenderDependencies.append(.product(name: "SAGAD3D12", package: "SAGA", condition: .when(platforms: [.windows])))
    swiftSettings.append(.define("SAGA_D3D12", .when(platforms: [.windows])))
}
if isSAGAMetalEnabled {
    for product in ["SAGA", "SAGACompiler", "SAGAMetal"] {
        adaRenderDependencies.append(.product(name: product, package: "SAGA", condition: .when(platforms: sagaMetalPlatforms)))
    }
    swiftSettings.append(.define("SAGA_RENDER", .when(platforms: sagaMetalPlatforms)))
    swiftSettings.append(.define("SAGA_METAL", .when(platforms: sagaMetalPlatforms)))
    if isSAGAMetalNativePassEnabled {
        swiftSettings.append(.define("SAGA_METAL_NATIVE_PASS", .when(platforms: sagaMetalPlatforms)))
    }
}

let adaEngineTarget: Target = .adaTarget(
    name: "AdaEngine",
    dependencies: adaEngineDependencies,
    resources: [
        .copy("Assets/Images")
    ],
    cSettings: [
        .define("GL_SILENCE_DEPRECATION")
    ],
    swiftSettings: adaEngineSwiftSettings,
    plugins: commonPlugins
)

let adaEngineEmbeddable: Target = .adaTarget(
    name: "AdaEngineEmbeddable",
    dependencies: [
        "AdaEngine",
        "AdaEngineMacros"
    ],
    swiftSettings: isSAGAMetalNativePassEnabled ? [.define("SAGA_METAL_NATIVE_PASS")] : []
)

let adaEngineMacros: Target = .macro(
    name: "AdaEngineMacros",
    dependencies: [
        .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
        .product(name: "SwiftCompilerPlugin", package: "swift-syntax")
    ],
)

// MARK: Other Targets

var targets: [Target] = [
    .target(
        name: "Detour",
        path: "Sources/RecastNavigation/Detour",
        sources: ["Source"],
        publicHeadersPath: "Include"
    ),
    .target(
        name: "Recast",
        path: "Sources/RecastNavigation/Recast",
        sources: ["Source"],
        publicHeadersPath: "Include"
    ),
    .target(name: "CNavigation", dependencies: ["Detour"]),
    .target(name: "CNavigationBaking", dependencies: ["CNavigation", "Detour", "Recast"]),
    .target(name: "AdaNavigation", dependencies: ["CNavigation", "Math"], swiftSettings: swiftSettings),
    .target(name: "AdaNavigationBaking", dependencies: ["AdaNavigation", "CNavigationBaking", "Math"], swiftSettings: swiftSettings),
    .testTarget(name: "AdaNavigationTests", dependencies: ["AdaNavigation", "AdaNavigationBaking", "Math"], swiftSettings: swiftSettings),
    .target(
        name: "SpineRuntimeC",
        exclude: ["LICENSE", "UPSTREAM.md"],
        publicHeadersPath: "include"
    ),
    .target(name: "AdaSpineBridgeC", dependencies: ["SpineRuntimeC"]),
    .target(name: "AdaSpineRuntime", dependencies: ["AdaSpineBridgeC"], swiftSettings: swiftSettings),
    .adaTarget(
        name: "AdaSpine",
        dependencies: ["AdaSpineRuntime", "AdaApp", "AdaAssets", "AdaCorePipelines", "AdaECS", "AdaRender", "AdaTransform", "AdaUtils", "Math"],
        resources: [.copy("Assets")],
        swiftSettings: swiftSettings
    ),
    .testTarget(name: "AdaSpineTests", dependencies: ["AdaSpineRuntime"], resources: [.copy("Fixtures")]),
    .testTarget(name: "AdaSpineIntegrationTests", dependencies: ["AdaSpine", "AdaApp", "AdaAssets", "AdaCorePipelines", "AdaECS", "AdaRender", "AdaTransform", "AdaUtils", "Math"]),
    .target(
        name: "CGamepad",
        linkerSettings: [.linkedLibrary("xinput", .when(platforms: [.windows]))]
    ),
    .target(
        name: "CAndroid",
        dependencies: [.target(name: "CGamepad", condition: .when(platforms: [.android]))],
        linkerSettings: [
            // Sample gamepad input at the queue read shared by the NativeActivity hosts.
            .unsafeFlags(["-Xlinker", "--wrap=AInputQueue_getEvent"], .when(platforms: [.android])),
            .linkedLibrary("android", .when(platforms: [.android])),
            .linkedLibrary("log", .when(platforms: [.android])),
        ]
    ),
    adaEngineTarget,
    adaEngineEmbeddable,
    adaEngineMacros,
    .adaTarget(name: "Math"),
    .target(
        name: "CManifold",
        exclude: ["Vendor/LICENSE", "Vendor/AUTHORS", "Vendor/UPSTREAM.json", "README.md", "THIRD_PARTY_NOTICES.txt"],
        publicHeadersPath: "include",
        cxxSettings: [
            .headerSearchPath("Vendor/include"), .headerSearchPath("Vendor/src"),
            .define("MANIFOLD_PAR", to: "-1"), .define("MANIFOLD_NO_IOSTREAM"), .define("MANIFOLD_NO_FILESYSTEM")
        ]
    ),
    .target(
        name: "AdaGeometry",
        dependencies: [
            "Math",
            .target(name: "CManifold", condition: .when(platforms: [.macOS, .windows, .linux], traits: ["MeshTerrainAuthoring"]))
        ],
        swiftSettings: swiftSettings
    ),
    .adaTarget(name: "AdaSpatial", dependencies: ["AdaECS", "AdaTransform", "Math"]),
    .testTarget(name: "AdaSpatialTests", dependencies: ["AdaSpatial", "AdaECS", "AdaTransform", "Math"], swiftSettings: swiftSettings),
    .adaTarget(
        name: "AdaApp",
        dependencies: [
            "AdaUtils",
            "AdaECS",
            .product(
                name: "JavaScriptEventLoop",
                package: "JavaScriptKit",
                condition: .when(platforms: [.wasi])
            )
        ],
        swiftSettings: swiftSettings
    ),
    .target(
        name: "CWindowsFileDrop",
        linkerSettings: [
            .linkedLibrary("Ole32", .when(platforms: [.windows])),
            .linkedLibrary("Shell32", .when(platforms: [.windows])),
            .linkedLibrary("User32", .when(platforms: [.windows])),
            .linkedLibrary("Uuid", .when(platforms: [.windows])),
        ]
    ),
    .adaTarget(
        name: "AdaPlatform",
        dependencies: [
            .product(name: "Mado", package: "Mado", condition: .when(platforms: madoWindowPlatforms)),
            .target(name: "X11", condition: .when(platforms: [.linux])),
            .target(name: "CWindowsFileDrop", condition: .when(platforms: [.windows])),
            "AdaUtils",
            "AdaECS",
            "AdaApp",
            .target(name: "CAndroid", condition: .when(platforms: [.android])),
            "AdaUI",
            .product(
                name: "JavaScriptKit",
                package: "JavaScriptKit",
                condition: .when(platforms: [.wasi])
            ),
            .product(
                name: "JavaScriptEventLoop",
                package: "JavaScriptKit",
                condition: .when(platforms: [.wasi])
            )
        ],
        swiftSettings: swiftSettings,
        linkerSettings: [.linkedLibrary("Comctl32", .when(platforms: [.windows]))]
    ),
    .adaTarget(
        name: "AdaMultiplayer",
        dependencies: [
            "AdaApp",
            "AdaECS",
            "AdaEngineMacros",
            "AdaTransform",
            "AdaUtils",
            "Math",
            .target(name: "CWindowsWebSocket", condition: .when(platforms: [.windows])),
            .product(
                name: "JavaScriptKit",
                package: "JavaScriptKit",
                condition: .when(platforms: [.wasi])
            ),
            .product(
                name: "JavaScriptFoundationCompat",
                package: "JavaScriptKit",
                condition: .when(platforms: [.wasi])
            )
        ],
        swiftSettings: swiftSettings
    ),
    .target(
        name: "CWindowsWebSocket",
        publicHeadersPath: "include",
        linkerSettings: [.linkedLibrary("Winhttp", .when(platforms: [.windows]))]
    ),
    .adaTarget(
        name: "AdaECS",
        dependencies: [
            .product(name: "Collections", package: "swift-collections"),
            .product(name: "BitCollections", package: "swift-collections"),
            .product(name: "Atomics", package: "swift-atomics"),
            "AdaEngineMacros",
            "AdaUtils",
            "Math"
        ],
        swiftSettings: swiftSettings
    ),
    .target(
        name: "AdaScriptCompilerCore",
        swiftSettings: swiftSettings
    ),
    .target(
        name: "CAdaNativeExtension",
        publicHeadersPath: "include",
        linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux, .android]))]
    ),
    .adaTarget(
        name: "AdaScripting",
        dependencies: [
            "AdaAnimation",
            "AdaEngineMacros",
            "AdaScriptCompilerCore",
            .target(name: "CAdaNativeExtension", condition: .when(platforms: [.windows, .linux, .android, .macOS])),
            .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.android])),
            "AdaApp",
            "AdaAssets",
            "AdaECS",
            "AdaInput",
            "AdaMultiplayer",
            "AdaRender",
            "AdaTilemap",
            "AdaScene",
            "AdaUI",
            gravityTarget("Gravity"),
            gravityTarget("GravityAOT")
        ],
        swiftSettings: swiftSettings
    ),
    .adaTarget(
        name: "AdaUtils",
        dependencies: [
            .target(name: "CAndroid", condition: .when(platforms: [.android])),
            .product(name: "Collections", package: "swift-collections"),
            .product(name: "BitCollections", package: "swift-collections"),
            "AdaEngineMacros",
            "Math",
            .product(
                name: "JavaScriptEventLoop",
                package: "JavaScriptKit",
                condition: .when(platforms: [.wasi])
            )
        ],
        swiftSettings: swiftSettings
    ),
    .adaTarget(
        name: "AdaAnimation",
        dependencies: [
            "AdaECS",
            "AdaUtils",
            "Math"
        ],
        swiftSettings: swiftSettings
    ),
    .adaTarget(
        name: "AdaCorePipelines",
        dependencies: [
            "AdaECS",
            "AdaApp",
            "AdaAssets",
            "AdaRender",
            "AdaUtils",
            "Math"
        ],
        resources: [
            .copy("Assets/Shaders")
        ],
        swiftSettings: swiftSettings
    ),
    .adaTarget(
        name: "AdaUtilsTesting",
        dependencies: [
            "AdaUtils"
        ],
        swiftSettings: swiftSettings
    ),
    .adaTarget(
        name: "AdaAssets",
        dependencies: [
            "AdaAnimation",
            "AdaGeometry",
            "AdaApp",
            "AdaUtils",
            "Math",
            .product(
        name: "Yams",
        package: "Yams",
        condition: .when(platforms: applePlatforms + [.linux, .windows, .android])
    ),
            .product(
                name: "JavaScriptKit",
                package: "JavaScriptKit",
                condition: .when(platforms: [.wasi])
            ),
            .product(
                name: "JavaScriptFoundationCompat",
                package: "JavaScriptKit",
                condition: .when(platforms: [.wasi])
            )
        ],
        swiftSettings: swiftSettings
    ),
    .adaTarget(
        name: "AdaAudio",
        dependencies: [
            "AdaApp",
            "AdaECS",
            "AdaRender",
            "AdaUtils",
            "AdaAssets",
            "AdaTransform",
            "miniaudio",
            "Math",
            .product(name: "Atomics", package: "swift-atomics"),
            .product(name: "JavaScriptKit", package: "JavaScriptKit", condition: .when(platforms: [.wasi]))
        ],
        // Swift's Clang importer must see the same miniaudio layout as its C target.
        swiftSettings: swiftSettings + [
            .unsafeFlags(["-Xcc", "-DMA_NO_DEVICE_IO", "-Xcc", "-DMA_NO_THREADING"], .when(platforms: [.wasi]))
        ]
    ),
    .adaTarget(
        name: "AdaTransform",
        dependencies: [
            "AdaApp",
            "AdaECS",
            "Math"
        ],
        swiftSettings: swiftSettings
    ),
    .adaTarget(
        name: "AdaRender",
        dependencies: adaRenderDependencies,
        resources: [
            .copy("Assets/Shaders")
        ],
        swiftSettings: swiftSettings,
        plugins: commonPlugins
    ),
    .adaTarget(
        name: "AdaText",
        dependencies: [
            "AdaApp",
            "AdaECS",
            "AdaTransform",
            "Math",
            "AdaRender",
            "AtlasFontGenerator",
            "AdaTextShaper",
            .product(name: "Markdown", package: "swift-markdown"),
        ],
        resources: [
            .copy("Assets")
        ],
        swiftSettings: swiftSettings
    ),
    .target(name: "AdaUIDescription", dependencies: [.product(name: "Yams", package: "Yams")], swiftSettings: swiftSettings),
    .testTarget(name: "AdaUIDescriptionTests", dependencies: ["AdaUIDescription"]),
    .target(
        name: "AdaA2UI",
        dependencies: ["AdaAssets", "AdaRender", "AdaUI", "AdaUIDescription"],
        resources: [.process("Resources")],
        swiftSettings: swiftSettings
    ),
    .adaTarget(
        name: "AdaUI",
        dependencies: [
            "AdaUIDescription",
            "AdaAssets",
            "AdaAnimation",
            "AdaApp",
            "AdaECS",
            "AdaTransform",
            "AdaText",
            "AdaUtils",
            "Math",
            "AdaRender",
            "AdaCorePipelines",
            "AdaInput",
            "AdaEngineMacros",
        ],
        resources: [
            .copy("Assets/Icons"),
            .copy("Assets/Shaders"),
        ],
        swiftSettings: swiftSettings
    ),
    .adaTarget(
        name: "AdaInput",
        dependencies: [
            "AdaApp",
            "AdaECS",
            "AdaTransform",
            .target(name: "CGamepad", condition: .when(platforms: [.windows, .linux, .android])),
            .target(name: "CAndroid", condition: .when(platforms: [.android])),
            .product(name: "JavaScriptKit", package: "JavaScriptKit", condition: .when(platforms: [.wasi])),
        ],
        swiftSettings: swiftSettings
    ),
    .adaTarget(
        name: "AdaScene",
        dependencies: [
            "AdaGeometry",
            "AdaApp",
            "AdaAssets",
            "AdaECS",
            "AdaAnimation",
            "box2d",
            "AdaNavigation",
            "AdaTransform",
            "AdaText",
            "AdaAudio",
            "AdaCorePipelines",
            "AdaRender",
            "AdaUI",
            "AdaPhysics"
        ],
        swiftSettings: swiftSettings + [
            // Swift 6.3.2 debug WASI can corrupt the heap when publishing large terrain values.
            .unsafeFlags(["-Xfrontend", "-disable-large-loadable-types-reg2mem"], .when(platforms: [.wasi], configuration: .debug))
        ]
    ),
    .adaTarget(
        name: "AdaTilemap",
        dependencies: [
            "AdaApp",
            "AdaAssets",
            "AdaECS",
            "Math",
            "AdaPhysics",
            "AdaSprite"
        ],
        resources: [.copy("Assets")],
        swiftSettings: swiftSettings
    ),
    .adaTarget(
        name: "AdaPhysics",
        dependencies: [
            "AdaApp",
            "AdaAssets",
            "AdaECS",
            "Math",
            "box2d",
            "box3d",
            "AdaRender",
            "AdaCorePipelines"
        ],
        swiftSettings: swiftSettings
    ),
    .adaTarget(
        name: "AdaSprite",
        dependencies: [
            "AdaApp",
            "AdaAssets",
            "AdaECS",
            "AdaInput",
            "AdaText",
            "AdaUtils",
            "Math",
            "AdaRender",
            "AdaCorePipelines"
        ],
        resources: [
            .copy("Assets")
        ],
        swiftSettings: swiftSettings
    ),
    .adaTarget(
        name: "AdaWeb",
        dependencies: [
            "AdaApp",
            "AdaAssets",
            "AdaPlatform",
            "AdaRender",
            "AdaUI",
            .product(
                name: "JavaScriptKit",
                package: "JavaScriptKit",
                condition: .when(platforms: [.wasi])
            ),
            .product(
                name: "JavaScriptEventLoop",
                package: "JavaScriptKit",
                condition: .when(platforms: [.wasi])
            )
        ],
        swiftSettings: swiftSettings
    ),
]

targets.append(
    .executableTarget(
        name: "AdaScriptTest",
        dependencies: ["AdaScripting"],
        path: "Tools/AdaScriptTest"
    )
)

targets.append(
    .executableTarget(
        name: "AdaWebPlayerPackager",
        dependencies: ["AdaScriptCompilerCore"],
        path: "Tools/AdaWebPlayerPackager"
    )
)

targets.append(
    .executableTarget(
        name: "AdaWebPlayer",
        dependencies: [
            "AdaStudioCore",
            "AdaEngine", "AdaScriptCompilerCore", "AdaAssets", "AdaScripting", "AdaA2UI", "AdaUIDescription",
            .product(name: "Yams", package: "Yams"),
            "AdaMultiplayer",
            .product(name: "JavaScriptKit", package: "JavaScriptKit", condition: .when(platforms: [.wasi])),
            .product(name: "JavaScriptEventLoop", package: "JavaScriptKit", condition: .when(platforms: [.wasi]))
        ],
        path: "Tools/AdaWebPlayer",
        linkerSettings: wasmExecutableLinkerSettings + [
            .unsafeFlags(["-Xlinker", "--strip-debug"], .when(platforms: [.wasi], configuration: .release))
        ]
    )
)

targets.append(.target(
    name: "AdaWGSLCompiler",
    dependencies: [.product(name: "SAGACompiler", package: "SAGA")]
))

if !isAndroidBuildEnabled {
    products.append(.executable(name: "CanvasDemo", targets: ["CanvasDemo"]))
    targets.append(.executableTarget(
        name: "CanvasDemo",
        dependencies: ["AdaEngine"],
        path: "Examples/CanvasShaders",
        exclude: ["sprite_outline.gdshader", "tint.gdshader", "frost.wesl", "grayscale.wesl", "pixelate.gdshader"],
        resources: [.copy("GameAssets")],
        linkerSettings: wasmExecutableLinkerSettings
    ))
}

if isWebExportEnabled || !isAndroidBuildEnabled {
    products.append(.executable(name: "AdaShaderGraphBaker", targets: ["AdaShaderGraphBaker"]))
    targets.append(.executableTarget(
        name: "AdaShaderGraphBaker",
        dependencies: [
            "AdaAssets", "AdaCorePipelines", "AdaRender", "AdaSprite", "AdaWGSLCompiler",
            .product(name: "SAGACompiler", package: "SAGA")
        ],
        path: "Plugins/AdaShaderGraphBaker"
    ))
}

if isWebExportEnabled {
    products.append(.executable(name: "WASMShowcase", targets: ["WASMShowcase"]))
    targets.append(.executableTarget(
        name: "WASMShowcase",
        dependencies: [
            "AdaEngine",
            .product(name: "JavaScriptKit", package: "JavaScriptKit", condition: .when(platforms: [.wasi]))
        ],
        path: "Benchmarks/WASM/Sources",
        linkerSettings: wasmExecutableLinkerSettings + [
            .unsafeFlags(["-Xlinker", "--strip-debug"], .when(platforms: [.wasi], configuration: .release))
        ]
    ))
    products.append(.executable(name: "WebXRRoom", targets: ["WebXRRoom"]))
    targets.append(.executableTarget(
        name: "WebXRRoom",
        dependencies: ["AdaEngine", "AdaWebXR"],
        path: "Sources/OpenXRRoom",
        swiftSettings: swiftSettings,
        linkerSettings: wasmExecutableLinkerSettings
    ))
    targets.append(.target(
        name: "AdaWebXR",
        dependencies: [
            "AdaEngine", "AdaApp", "AdaRender", "AdaAssets", "AdaPlatform",
            .product(name: "JavaScriptEventLoop", package: "JavaScriptKit", condition: .when(platforms: [.wasi])),
            .product(name: "JavaScriptKit", package: "JavaScriptKit", condition: .when(platforms: [.wasi]))
        ],
        path: "Sources/AdaOpenXR",
        exclude: ["OpenXRFrame.swift"],
        swiftSettings: swiftSettings
    ))
    products.append(.library(name: "AdaWGSLCompiler", targets: ["AdaWGSLCompiler"]))
    products.append(
        .plugin(name: "AdaWebExportPlugin", targets: [
            "AdaWebExportPlugin"
        ])
    )
}

if isWebExportEnabled || validatesContributorSwiftContexts {
    targets.append(
        .executableTarget(
            name: "AdaShaderTranspilerTool",
            dependencies: ["AdaWGSLCompiler"],
            path: "Plugins/AdaShaderTranspilerTool"
        )
    )

    targets.append(
        .plugin(
            name: "AdaWebExportPlugin",
            capability: .command(
                intent: .custom(
                    verb: "export-web",
                    description: "Export an AdaEngine executable target as a browser WebAssembly app"
                ),
                permissions: [
                    .writeToPackageDirectory(reason: "Write the exported web app bundle to the requested output directory"),
                    .allowNetworkConnections(scope: .all(), reason: "Resolve SwiftPM dependencies for the web build")
                ]
            ),
            dependencies: [
                .target(name: "AdaShaderTranspilerTool")
            ],
            path: "Plugins/AdaWebExportPlugin"
        )
    )
}

targets.append(
    .executableTarget(
        name: "TextureAtlasBuilderTool",
        dependencies: ["AdaRender"],
        path: "Plugins/TextureAtlasBuilderTool",
        swiftSettings: swiftSettings
    )
)

targets.append(
    .plugin(
        name: "TextureAtlasBuildPlugin",
        capability: .buildTool(),
        dependencies: [
            .target(name: "TextureAtlasBuilderTool")
        ],
        path: "Plugins/TextureAtlasBuildPlugin"
    )
)

targets.append(
    .plugin(
        name: "TextureAtlasCommandPlugin",
        capability: .command(
            intent: .custom(
                verb: "build-texture-atlas",
                description: "Run TextureAtlasBuilderTool (pass --config and --output-swift)"
            ),
            permissions: []
        ),
        dependencies: [
            .target(name: "TextureAtlasBuilderTool")
        ],
        path: "Plugins/TextureAtlasCommandPlugin"
    )
)

targets.append(
    .executableTarget(
        name: "AdaScriptGeneratorTool",
        dependencies: ["AdaScriptCompilerCore"],
        path: "Plugins/AdaScriptGeneratorTool"
    )
)

targets.append(
    .plugin(
        name: "AdaScriptBuildPlugin",
        capability: .buildTool(),
        dependencies: [
            .target(name: "AdaScriptGeneratorTool")
        ],
        path: "Plugins/AdaScriptBuildPlugin"
    )
)

// MARK: Extra

targets.append(.testTarget(
    name: "AdaGeometryTests",
    dependencies: ["AdaGeometry", "Math"],
    swiftSettings: swiftSettings + [
        .define("MESH_TERRAIN_AUTHORING", .when(platforms: [.macOS, .windows, .linux], traits: ["MeshTerrainAuthoring"]))
    ]
))

#if os(Linux)
let includesLinuxPlatformTests = true
#else
let includesLinuxPlatformTests = validatesContributorSwiftContexts
#endif

if includesLinuxPlatformTests {
    targets.append(.testTarget(
        name: "AdaPlatformTests",
        dependencies: [
            "AdaApp", "AdaPlatform", "AdaECS", "AdaInput", "AdaRender", "AdaUI", "AdaUtils", "Math",
            .target(name: "X11", condition: .when(platforms: [.linux])),
        ],
        swiftSettings: swiftSettings
    ))
}

#if os(Android) || os(Linux)
targets.append(.testTarget(name: "AdaEngineEmbeddableTests", dependencies: ["AdaEngineEmbeddable"]))
#endif

#if os(Android) || os(Linux) || os(Windows)
targets.append(.testTarget(name: "AdaScriptCompilerCoreTests", dependencies: ["AdaScriptCompilerCore"]))
#endif

// The target must exist on every host because AdaPlatform's dependency is conditional.
targets.append(.systemLibrary(name: "X11", pkgConfig: "x11", providers: [.apt(["libx11-dev", "libxi-dev"])]))

// MARK: - CXX Internal Targets

targets += [
    // Box2d

    .target(
        name: "box2d",
        exclude: [
            "src/box2d.natvis",
            "src/box2d.pc.in",
            "src/CMakeLists.txt",
            "src/contact_solver_wide.inl",
            "src/recording_ops.inl"
        ],
        sources: ["src"],
        publicHeadersPath: "include",
        cSettings: [
            .define("_POSIX_C_SOURCE", to: "200809L", .when(platforms: [.linux])),
            .unsafeFlags(["-w", "-ffp-contract=off"])
        ]
    ),

    // Box3d

    .target(
        name: "box3d",
        exclude: [
            ".github",
            "benchmark",
            "data",
            "docs",
            "extern",
            "samples",
            "shared",
            "test",
            "build.sh",
            "build_vs2026.bat",
            "CMakeLists.txt",
            "CMakePresets.json",
            "deploy_docs.sh",
            "LICENSE",
            "README.md"
        ],
        publicHeadersPath: "include",
        cSettings: [
            .define("_POSIX_C_SOURCE", to: "200809L", .when(platforms: [.linux])),
            .unsafeFlags(["-w", "-std=c17"])
        ]
    ),

    // LibPNG

    .target(
        name: "CImageDecoder",
        exclude: ["README.md"],
        sources: ["CImageDecoder.c"],
        publicHeadersPath: "include"
    ),

    .target(
        name: "libpng",
        dependencies: [
            .product(name: "ZLib", package: "zlib"),
        ],
        sources: [
            "libpng/png.c",
            "libpng/pngerror.c",
            "libpng/pngget.c",
            "libpng/pngmem.c",
            "libpng/pngpread.c",
            "libpng/pngread.c",
            "libpng/pngrio.c",
            "libpng/pngrtran.c",
            "libpng/pngrutil.c",
            "libpng/pngset.c",
            "libpng/pngtrans.c",
            "libpng/pngwio.c",
            "libpng/pngwrite.c",
            "libpng/pngwtran.c",
            "libpng/pngwutil.c",
        ],
        publicHeadersPath: "libpng/include",
        cSettings: [
            .define("PNG_ARM_NEON_OPT", to: "0"),
            .define("PNG_SETJMP_NOT_SUPPORTED", .when(platforms: [.wasi])),
            .unsafeFlags(["-mllvm", "-wasm-enable-sjlj"], .when(platforms: [.wasi])),
            .unsafeFlags(["-w"])
        ],
        linkerSettings: [
            .linkedLibrary("setjmp", .when(platforms: [.wasi]))
        ]
    ),
    // Select Objective-C implementation by destination, not the manifest host.
    .target(
        name: "miniaudioApple",
        path: "Sources/miniaudioApple",
        sources: ["AppleImplementation.m"],
        publicHeadersPath: "include",
        cSettings: [.unsafeFlags(["-w"])]
    ),
    .target(
        name: "miniaudio",
        dependencies: [.target(name: "miniaudioApple", condition: .when(platforms: applePlatforms))],
        sources: ["miniaudio.c"],
        publicHeadersPath: "include",
        cSettings: [
            .define("MA_NO_DEVICE_IO", .when(platforms: [.wasi])),
            .define("MA_NO_THREADING", .when(platforms: [.wasi])),
            .unsafeFlags(["-w"])
        ],
        linkerSettings: [
            .linkedFramework("AVFoundation", .when(platforms: [.iOS]))
        ]
    ),

    // MSDF

    .adaTarget(
        name: "AtlasFontGenerator",
        dependencies: [
            "MSDFAtlasGen",
            "HarfBuzz"
        ],
        publicHeadersPath: "include",
        cxxSettings: [
            .headerSearchPath("../harfbuzz"),
            .unsafeFlags(["-fno-exceptions"], .when(platforms: [.wasi])),
            .unsafeFlags(["-w"])
        ]
    ),
    .target(
        name: "AdaTextShaper",
        dependencies: [
            "HarfBuzz"
        ],
        publicHeadersPath: "include",
        cxxSettings: [
            .headerSearchPath("../harfbuzz"),
            .unsafeFlags(["-w"])
        ]
    ),
    .target(
        name: "HarfBuzz",
        path: "Sources/harfbuzz",
        sources: [
            "harfbuzz.cc"
        ],
        publicHeadersPath: ".",
        cxxSettings: [
            .headerSearchPath("."),
            .define("HB_NO_PRAGMA_GCC_DIAGNOSTIC_ERROR"),
            // The browser WASI profile uses a single-threaded event loop.
            .define("HB_NO_MT", .when(platforms: [.wasi])),
            .unsafeFlags(["-w"])
        ]
    ),
    .target(
        name: "MSDFGen",
        dependencies: [
            "freetype",
            "tinyxml"
        ],
        path: "Sources/msdf-atlas-gen/msdfgen",
        publicHeadersPath: ".",
        cxxSettings: [
            .define("MSDFGEN_USE_CPP11"),
            .headerSearchPath(".."),
            .unsafeFlags(["-fno-exceptions"], .when(platforms: [.wasi])),
            .unsafeFlags(["-mllvm", "-wasm-enable-sjlj"], .when(platforms: [.wasi])),
            .unsafeFlags(["-w"])
        ],
    ),
    .target(
        name: "MSDFAtlasGen",
        dependencies: [
            "MSDFGen"
        ],
        path: "Sources/msdf-atlas-gen/msdf-atlas-gen",
        publicHeadersPath: ".",
        cxxSettings: [
            .define("_CRT_SECURE_NO_WARNINGS"),
            .headerSearchPath(".."),
            .unsafeFlags(["-fno-exceptions"], .when(platforms: [.wasi])),
            .unsafeFlags(["-w"])
        ],
    ),
    .target(
        name: "freetype",
        path: "Sources/msdf-atlas-gen/freetype",
        sources: [
            "src/autofit/autofit.c",
            "src/base/ftbase.c",
            "src/base/ftbbox.c",
            "src/base/ftbdf.c",
            "src/base/ftbitmap.c",
            "src/base/ftcid.c",
            "src/base/ftdebug.c",
            "src/base/ftfstype.c",
            "src/base/ftgasp.c",
            "src/base/ftglyph.c",
            "src/base/ftgxval.c",
            "src/base/ftinit.c",
            "src/base/ftmm.c",
            "src/base/ftotval.c",
            "src/base/ftpatent.c",
            "src/base/ftpfr.c",
            "src/base/ftstroke.c",
            "src/base/ftsynth.c",
            "src/base/ftsystem.c",
            "src/base/fttype1.c",
            "src/base/ftwinfnt.c",
            "src/bdf/bdf.c",
            "src/bzip2/ftbzip2.c",
            "src/cache/ftcache.c",
            "src/cff/cff.c",
            "src/cid/type1cid.c",
            "src/gzip/ftgzip.c",
            "src/lzw/ftlzw.c",
            "src/pcf/pcf.c",
            "src/pfr/pfr.c",
            "src/psaux/psaux.c",
            "src/pshinter/pshinter.c",
            "src/psnames/psnames.c",
            "src/raster/raster.c",
            "src/sdf/sdf.c",
            "src/sfnt/sfnt.c",
            "src/smooth/smooth.c",
            "src/truetype/truetype.c",
            "src/type1/type1.c",
            "src/type42/type42.c",
            "src/winfonts/winfnt.c"
        ],
        publicHeadersPath: "include",
        cSettings: [
            .define("FT2_BUILD_LIBRARY"),
            .define("_CRT_SECURE_NO_WARNINGS"),
            .define("_CRT_NONSTDC_NO_WARNINGS"),
            .define("HAVE_UNISTD_H", to: "1", .when(platforms: [.wasi])),
            .unsafeFlags(["-mllvm", "-wasm-enable-sjlj"], .when(platforms: [.wasi])),
            .unsafeFlags(["-w"])
        ],
        linkerSettings: [
            .linkedLibrary("setjmp", .when(platforms: [.wasi]))
        ]
    ),
    .target(
        name: "tinyxml",
        path: "Sources/msdf-atlas-gen/tinyxml",
        publicHeadersPath: ".",
        cSettings: [
            .unsafeFlags(["-w"])
        ]
    )
]

// MARK: - Benchmarks

if ProcessInfo.processInfo.environment["ADAENGINE_REALISTIC_UI"] == "1" {
    products.append(.executable(name: "RealisticUI", targets: ["RealisticUI"]))
    targets.append(.executableTarget(
        name: "RealisticUI",
        dependencies: [
            "AdaApp", "AdaCorePipelines", "AdaECS", "AdaInput", "AdaRender", "AdaText",
            "AdaUI", "AdaUtils", "Math"
        ],
        path: "Benchmarks/RealisticUI/Sources",
        swiftSettings: swiftSettings
    ))
}

if isECSBenchmarkEnabled {
    products.append(.executable(name: "AdaECSBenchmarks", targets: ["AdaECSBenchmarks"]))
    targets.append(.executableTarget(
        name: "AdaECSBenchmarks",
        dependencies: [
            "AdaECS",
            .product(name: "Benchmark", package: "package-benchmark")
        ],
        path: "Benchmarks/AdaECSBenchmarks",
        swiftSettings: swiftSettings,
        plugins: [.plugin(name: "BenchmarkPlugin", package: "package-benchmark")]
    ))
    products.append(.executable(name: "AdaSpriteBenchmarks", targets: ["AdaSpriteBenchmarks"]))
    targets.append(.executableTarget(
        name: "AdaSpriteBenchmarks",
        dependencies: [
            "AdaCorePipelines",
            "AdaECS",
            "AdaRender",
            "AdaSprite",
            "AdaTransform",
            "AdaUtils",
            "Math",
            .product(name: "Benchmark", package: "package-benchmark")
        ],
        path: "Benchmarks/AdaSpriteBenchmarks",
        swiftSettings: swiftSettings,
        plugins: [.plugin(name: "BenchmarkPlugin", package: "package-benchmark")]
    ))
    products.append(.executable(name: "AdaScriptingBenchmarks", targets: ["AdaScriptingBenchmarks"]))
    targets.append(.executableTarget(
        name: "AdaScriptingBenchmarks",
        dependencies: [
            "AdaApp",
            "AdaECS",
            "AdaScripting",
            .product(name: "Benchmark", package: "package-benchmark")
        ],
        path: "Benchmarks/AdaScriptingBenchmarks",
        swiftSettings: swiftSettings,
        plugins: [.plugin(name: "BenchmarkPlugin", package: "package-benchmark")]
    ))
}

// MARK: - Tests

targets += [
    .testTarget(
        name: "AdaEngineTests",
        dependencies: ["AdaEngine", "AdaNavigationBaking", "AdaScriptAOTFixture", gravityTarget("GravityAOT")],
        exclude: ["Fixtures"],
    ),
    .testTarget(
        name: "MathTests",
        dependencies: [
            .product(name: "Numerics", package: "swift-numerics"),
            "Math"
        ],
    ),
    .testTarget(
        name: "AdaECSTests",
        dependencies: ["AdaECS", "Math"],
    ),
    .testTarget(
        name: "AdaMultiplayerTests",
        dependencies: ["AdaApp", "AdaECS", "AdaMultiplayer", "AdaTransform", "Math"],
    ),
    .testTarget(
        name: "AdaScriptingTests",
        dependencies: [
            "AdaScriptCompilerCore", "AdaScripting", "AdaApp", "AdaECS", "AdaInput", "AdaMultiplayer", "AdaRender", "AdaScene", "AdaSprite", "AdaTransform", "AdaUI", "Math",
            "AdaScriptInterfaceFixturePlugin",
            .product(name: "Yams", package: "Yams"),
        ] + ["AdaScriptAOTFixture"],
    ),
    .target(
        name: "AdaScriptInterfaceFixturePlugin",
        dependencies: ["AdaApp", "AdaScripting"],
        path: "Tests/AdaScriptInterfaceFixturePlugin"
    ),
    .testTarget(
        name: "AdaAssetsTests",
        dependencies: [
            "AdaAnimation",
            "AdaAssets",
            "Math"
        ],
        resources: [.copy("Fixtures")],
    ),
    .testTarget(
        name: "AdaAudioTests",
        dependencies: [
            "AdaAudio",
            "AdaAssets",
            "AdaECS",
        ],
        resources: [.copy("Fixtures")]
    ),
    .testTarget(
        name: "AdaTextTests",
        dependencies: [
            "AdaText", "AdaRender", "AdaWGSLCompiler"
        ],
        swiftSettings: isSAGAMetalNativePassEnabled ? [.define("SAGA_METAL_NATIVE_PASS", .when(platforms: sagaMetalPlatforms))] : []
    ),
    .testTarget(
        name: "AdaTransformTests",
        dependencies: [
            "AdaECS",
            "AdaTransform",
            "Math"
        ],
    ),
    .testTarget(
        name: "AdaUITests",
        dependencies: [
            "AdaA2UI",
            "AdaUI",
            "AdaPlatform",
            "AdaUtils",
            "AdaInput",
            "AdaRender",
            "AdaCorePipelines",
            "Math"
        ],
        resources: [
            .process("Resources")
        ],
    ),
    .testTarget(
        name: "AdaAnimationTests",
        dependencies: [
            "AdaAnimation",
            "Math"
        ]
    ),
    .testTarget(
        name: "AdaRenderTests",
        dependencies: [
            "AdaAssets",
            "AdaRender",
            "AdaWGSLCompiler",
            "Math",
            "AdaUtilsTesting"
        ],
        resources: [
            .copy("Fixtures/Images")
        ],
        swiftSettings: (isSAGANativeEnabled ? [.define("SAGA_NATIVE")] : [])
            + (isSAGAMetalEnabled ? [.define("SAGA_METAL", .when(platforms: [.macOS]))] : [])
            + (isSAGAMetalNativePassEnabled ? [.define("SAGA_METAL_NATIVE_PASS", .when(platforms: [.macOS]))] : [])
    ),
    .testTarget(
        name: "AdaInputTests",
        dependencies: [
            "AdaInput",
            "AdaUI",
            "Math"
        ],
    ),
    .testTarget(
        name: "AdaUtilsTests",
        dependencies: [
            "AdaUtils",
            "Math"
        ],
    ),
    .testTarget(
        name: "AdaSpriteTests",
        dependencies: [
            "AdaSprite",
            "Math"
        ]
    ),
    .testTarget(
        name: "AdaSceneTests",
        dependencies: [
            "AdaNavigation",
            "AdaNavigationBaking",
            "AdaPhysics",
            "AdaTransform",
            "AdaApp",
            "AdaAssets",
            "AdaScene",
            "AdaAnimation",
            "AdaECS",
            "AdaInput",
            "AdaRender",
            "Math"
        ]
    )
]

#if os(macOS)
// targets.append(contentsOf: swiftLintTargets)
#endif

// MARK: - Package -

let package = Package(
    name: "AdaEngine",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v18),
        .tvOS(.v18),
        .visionOS(.v2),
        .macOS(.v15),
    ],
    products: products,
    traits: [
        .trait(
            name: .wgpuTrait,
            description: "Enable WebGPU support"
        ),
        .trait(name: "MeshTerrainAuthoring", description: "Enable the desktop triangle authoring kernel; compiled players do not require it")
    ],
    dependencies: [],
    targets: targets,
    cLanguageStandard: .c17,
    cxxLanguageStandard: .cxx17
)

if let gravityDevelopmentPath {
    package.dependencies.append(.package(name: "gravity-lang", path: gravityDevelopmentPath))
} else {
    // Source-control consumers cannot resolve local package dependencies.
    // Build the patched AdaScript sources from this checkout as engine targets.
    package.products += [
        .library(name: "GravityAOT", targets: ["GravityAOT"]),
        .library(name: "CGravity", targets: ["CGravity"]),
    ]
    package.targets += [
        .target(
            name: "CGravity",
            path: "Sources/gravity-lang/src",
            exclude: ["cli"],
            publicHeadersPath: ".",
            // Both libc implementations hide POSIX declarations such as setenv in C17 mode.
            cSettings: [.define("_DEFAULT_SOURCE", .when(platforms: [.linux, .wasi]))]
        ),
        .target(name: "GravityAOT", dependencies: ["CGravity"], path: "Sources/gravity-lang/binding/GravityAOT"),
        .target(name: "Gravity", dependencies: ["CGravity", "GravitySwiftMacros"], path: "Sources/gravity-lang/binding/GravitySwift"),
        .macro(
            name: "GravitySwiftMacros",
            dependencies: [
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
            ],
            path: "Sources/gravity-lang/binding/GravitySwiftMacros"
        ),
    ]
}

package.targets.append(.target(
    name: "AdaStudioCore",
    dependencies: [.product(name: "Yams", package: "Yams"), .product(name: "ZLib", package: "zlib")],
    path: "Editor/StudioCore/Sources/AdaStudioCore"
))

package.targets.append(.target(
    name: "AdaScriptAOTFixture",
    dependencies: [gravityTarget("CGravity")],
    path: "Tests/AdaScriptAOTFixture",
    exclude: ["Movement.ada", "HostAdapters.ada", "Async.ada", "Navigation.ada", "ShaderGraph.ada", "SwiftInterfaces.ada", "QuerySlots.ada", "Lifetime.ada"],
    publicHeadersPath: "include"
))

package.dependencies += [
    // The supported WASI SDK traps in _swift_stdlib_immortalize with Swift Collections 1.7.6.
    isWebExportEnabled
        ? .package(url: "https://github.com/apple/swift-collections", exact: "1.4.1")
        : .package(url: "https://github.com/apple/swift-collections", from: "1.3.0"),
    .package(url: "https://github.com/apple/swift-log", from: "1.8.0"),
    .package(url: "https://github.com/apple/swift-distributed-tracing", from: "1.0.0"),
    .package(url: "https://github.com/apple/swift-service-context", from: "1.0.0"),
    .package(url: "https://github.com/apple/swift-numerics", from: "1.1.1"),
    .package(url: "https://github.com/apple/swift-atomics", from: "1.3.0"),
    .package(url: "https://github.com/apple/swift-crypto.git", from: "4.0.0"),
    .package(url: "https://github.com/the-swift-collective/zlib.git", from: "1.3.2"),
    .package(url: "https://github.com/swiftlang/swift-markdown.git", from: "0.7.3"),
    // TODO: SpectralDragon packages should move to AdaEngine
    ProcessInfo.processInfo.environment["ADAENGINE_YAMS_PACKAGE_PATH"].map { .package(name: "Yams", path: $0) }
        ?? .package(url: "https://github.com/SpectralDragon/Yams.git", revision: "3709e2865e029167c701fc5a8189560a0d855ddf"),
    // Plugins
    .package(url: "https://github.com/apple/swift-docc-plugin", from: "1.4.5"),
    .package(url: "https://github.com/swiftlang/swift-syntax", "602.0.0"..<"604.0.0"),
]

#if os(Windows)
// Windows Web exports run in the Linux WSL worker. The WASI-only package's
// command plugins cannot compile on a native Windows test host (Darwin stderr).
// Platform conditions on product edges alone do not stop SwiftPM compiling them.
for target in package.targets {
    target.dependencies.removeAll { dependency in
        if case let .productItem(_, name, _, _) = dependency {
            return name == "JavaScriptKit"
        }
        return false
    }
}
#else
// Keep the bundled JavaScriptKit BridgeJS runtime at the same ABI version.
package.dependencies.append(.package(url: "https://github.com/swiftwasm/JavaScriptKit.git", exact: "0.59.0"))
#endif

if isECSBenchmarkEnabled {
    package.dependencies.append(.package(
        url: "https://github.com/ordo-one/package-benchmark",
        .upToNextMinor(from: "1.29.0")
    ))
}

if !isWebExportEnabled && !isAndroidBuildEnabled {
    package.dependencies.append(
        .package(url: "https://github.com/SimplyDanny/SwiftLintPlugins", from: "0.62.1")
    )
}

if let sagaPath = sagaCheckoutPath {
    package.dependencies.append(.package(name: "SAGA", path: sagaPath))
} else {
    // Vulkan draw grouping, bounded window submissions and acceleration build ordering.
    let sagaRevision = "013b612b881b8869939f177e9c799a141980cea8"
    package.dependencies.append(.package(
        url: "https://github.com/AdaEngine/SAGA.git",
        revision: sagaRevision
    ))
}

if let madoPath = madoDevelopmentPath, !madoPath.isEmpty {
    package.dependencies.append(.package(name: "Mado", path: madoPath))
} else {
    package.dependencies.append(.package(
        url: "https://github.com/AdaEngine/Mado.git",
        revision: "336966f3e99fc28978ce388aebdb61669354b2ef"
    ))
}

private extension Target {
    /// Creates a regular target.
    ///
    /// A target can contain either Swift or C-family source files, but not both. It contains code that is built as
    /// a regular module for inclusion in a library or executable product, but that cannot itself be used as
    /// the main target of an executable product.
    ///
    /// - Parameters:
    ///   - name: The name of the target.
    ///   - dependencies: The dependencies of the target. A dependency can be another target in the package or a product from a package dependency.
    ///   - path: The custom path for the target. By default, the Swift Package Manager requires a target's sources to reside at predefined search paths;
    ///       for example, `[PackageRoot]/Sources/[TargetName]`.
    ///       Don't escape the package root; for example, values like `../Foo` or `/Foo` are invalid.
    ///   - exclude: A list of paths to files or directories that the Swift Package Manager shouldn't consider to be source or resource files.
    ///       A path is relative to the target's directory.
    ///       This parameter has precedence over the ``sources`` parameter.
    ///   - sources: An explicit list of source files. If you provide a path to a directory,
    ///       Swift Package Manager searches for valid source files recursively.
    ///   - resources: An explicit list of resources files.
    ///   - publicHeadersPath: The directory that contains public headers of a C-family library target.
    ///   - packageAccess: Allows package symbols from other targets in the package.
    ///   - cSettings: The C settings for this target.
    ///   - cxxSettings: The C++ settings for this target.
    ///   - swiftSettings: The Swift settings for this target.
    ///   - linkerSettings: The linker settings for this target.
    ///   - plugins: The plug-ins used by this target
    static func adaTarget(
        name: String,
        dependencies: [Dependency] = [],
        path: String? = nil,
        exclude: [String] = [],
        sources: [String]? = nil,
        resources: [Resource]? = nil,
        publicHeadersPath: String? = nil,
        packageAccess: Bool = true,
        cSettings: [CSetting]? = nil,
        cxxSettings: [CXXSetting]? = nil,
        swiftSettings: [SwiftSetting]? = nil,
        linkerSettings: [LinkerSetting]? = nil,
        plugins: [PluginUsage]? = nil
    ) -> Target {
        .target(
            name: name,
            dependencies: [
                .product(name: "Logging", package: "swift-log"),
                .product(name: "Tracing", package: "swift-distributed-tracing"),
                .product(name: "ServiceContextModule", package: "swift-service-context"),
            ] + dependencies,
            path: path,
            exclude: exclude,
            sources: sources,
            resources: resources,
            publicHeadersPath: publicHeadersPath,
            packageAccess: packageAccess,
            cSettings: cSettings,
            cxxSettings: cxxSettings,
            swiftSettings: swiftSettings,
            linkerSettings: linkerSettings,
            plugins: plugins
        )
    }
}

// MARK: - Traits

if ProcessInfo.processInfo.environment["ADAENGINE_OPENXR"] == "1", isSAGANativeEnabled {
    let platform = isAndroidBuildEnabled ? "android" : "windows"
    var headers: [CSetting] = [.headerSearchPath("../../.build-tools/sdk/\(platform)/include")]
    if let vulkan = ProcessInfo.processInfo.environment["VULKAN_SDK"], !isAndroidBuildEnabled {
        headers.append(.unsafeFlags(["-I", vulkan + "/Include"], .when(platforms: [.windows])))
    }
    let xrSettings: [SwiftSetting] = [.define("ADA_OPENXR", .when(platforms: [.windows, .android]))]
    if isAndroidBuildEnabled, let android = package.targets.first(where: { $0.name == "CAndroid" }) {
        android.cSettings = (android.cSettings ?? []) + [.define("ADA_OPENXR")]
    }
    for render in package.targets where ["AdaRender", "AdaCorePipelines"].contains(render.name) {
        render.swiftSettings = (render.swiftSettings ?? []) + xrSettings
    }
    package.products.append(.library(name: "AdaOpenXR", targets: ["AdaOpenXR"]))
    package.targets.append(.target(name: "COpenXR", cSettings: headers))
    package.targets.append(.target(
        name: "AdaOpenXR",
        dependencies: [
            "AdaEngine", "COpenXR", "AdaApp", "AdaAssets", "AdaRender", "AdaPlatform",
            .target(name: "CAndroid", condition: .when(platforms: [.android])),
            .product(name: "SAGAVulkan", package: "SAGA")
        ],
        swiftSettings: swiftSettings
    ))
    package.targets.append(.testTarget(name: "AdaOpenXRTests", dependencies: ["AdaOpenXR", "COpenXR", "AdaEngine", "AdaRender"]))
    if isAndroidBuildEnabled {
        package.products.append(.library(name: "OpenXRRoom", type: .dynamic, targets: ["OpenXRRoom"]))
        package.targets.append(.target(name: "OpenXRRoom", dependencies: ["AdaEngine", "AdaOpenXR", "CAndroid"]))
    } else {
        package.products.append(.executable(name: "OpenXRRoom", targets: ["OpenXRRoom"]))
        package.targets.append(.executableTarget(name: "OpenXRRoom", dependencies: ["AdaEngine", "AdaOpenXR"]))
    }
}

var defaultTraits: Set<String> = []

if isWGPUEnabled {
    defaultTraits.insert(.wgpuTrait)
}

package.traits.insert(
    .default(enabledTraits: defaultTraits)
)
