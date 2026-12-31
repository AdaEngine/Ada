#!/usr/bin/env python3
"""Stage production Shader Graph CPU/VM/AOT tests in a small, relocatable package."""
import argparse
import json
import shutil
from pathlib import Path

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("destination", type=Path)
destination = parser.parse_args().destination.resolve()
tests = destination / "Tests/ShaderGraphValidationTests"
tests.mkdir(parents=True, exist_ok=True)
for relative in [
    "Tests/AdaRenderTests/ShaderGraphTests.swift",
    "Tests/AdaRenderTests/ShaderGraphProgramTests.swift",
    "Tests/AdaRenderTests/ShaderGraphMaterialTests.swift",
    "Tests/AdaRenderTests/ShaderGraphEffectTests.swift",
    "Tests/AdaRenderTests/ShaderGraphArchiveTests.swift",
    "Tests/AdaECSTests/DynamicQueryTests.swift",
    "Tests/AdaSceneTests/ShaderGraphModelSourceTests.swift",
    "Tests/AdaSceneTests/ShaderGraphPrimitiveSourceTests.swift",
    "Tests/AdaScriptingTests/ShaderGraphScriptTests.swift",
    "Tests/AdaEngineTests/PluginLoadingTests.swift",
    "Tests/AdaShaderGraphBakerTests/ShaderGraphBakerTests.swift",
    "Tests/AdaShaderGraphBakerTests/WebExportSupportTests.swift",
]:
    source = root / relative
    content = source.read_text(encoding="utf-8")
    content = content.replace("@testable import AdaShaderGraphBaker", "@testable import ShaderGraphValidationSupport")
    (tests / source.name).write_text(content, encoding="utf-8")
shutil.copytree(root / "Tests/AdaScriptAOTFixture", destination / "Tests/AdaScriptAOTFixture", dirs_exist_ok=True)
# The executable calls package-scoped APIs. Build it in AdaEngine and stage only
# the helpers that these tests import directly.
support = destination / "Sources/ShaderGraphValidationSupport"
support.mkdir(parents=True, exist_ok=True)
shutil.copy2(root / "Plugins/AdaShaderGraphBaker/ShaderGraphBakeVariants.swift", support)
shutil.copy2(root / "Plugins/AdaWebExportPlugin/WebExportSupport.swift", support)
modules = ["AdaApp", "AdaCorePipelines", "AdaECS", "AdaRender", "AdaScene", "AdaScriptCompilerCore", "AdaScripting", "AdaSprite", "AdaUtils", "AdaTransform", "Math"]
dependencies = ",\n".join('.product(name: ' + json.dumps(name) + ', package: "AdaEngine")' for name in modules)
excluded = sorted(file.name for file in (root / "Tests/AdaScriptAOTFixture").glob("*.ada"))
(destination / "Package.swift").write_text('''// swift-tools-version: 6.2
import Foundation
import PackageDescription
let gravityPath = ProcessInfo.processInfo.environment["ADAENGINE_GRAVITY_PACKAGE_PATH"].flatMap {
    $0.isEmpty ? nil : $0
}
let gravityPackageName = gravityPath == nil ? "AdaEngine" : "gravity-lang"
let gravityPackages: [Package.Dependency] = gravityPath.map { [.package(name: "gravity-lang", path: $0)] } ?? []
let package = Package(name: "ShaderGraphScriptingValidation", platforms: [.macOS(.v15)], dependencies: [
    .package(name: "AdaEngine", path: ''' + json.dumps(str(root)) + ''')
] + gravityPackages, targets: [
    .target(name: "ShaderGraphValidationSupport", dependencies: [.product(name: "AdaRender", package: "AdaEngine")]),
    .target(name: "AdaScriptAOTFixture", dependencies: [.product(name: "CGravity", package: gravityPackageName)],
        path: "Tests/AdaScriptAOTFixture", exclude: ''' + json.dumps(excluded) + ''', publicHeadersPath: "include"),
    .testTarget(name: "ShaderGraphValidationTests", dependencies: [
''' + dependencies + ''', "ShaderGraphValidationSupport", "AdaScriptAOTFixture", .product(name: "GravityAOT", package: gravityPackageName)])
])
''')
print(destination)
