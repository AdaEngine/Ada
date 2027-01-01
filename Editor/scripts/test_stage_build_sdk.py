"""Filesystem regression for the standalone SDK staging path."""

import importlib.util
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("stage_build_sdk", Path(__file__).with_name("stage-build-sdk.py"))
sdk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sdk)


class StageSDKTests(unittest.TestCase):

    def test_sdk_records_only_the_engine_release_from_its_own_sources(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            engine = root / "engine"
            compiler = root / "compiler"
            compiler.mkdir()
            for host in ("gravity", "gravity.exe"):
                binary = compiler / host
                binary.touch()
                binary.chmod(0o755)
            destination = root / "BuildSDK"
            declaration = engine / "Sources/AdaScriptCompilerCore/AdaScriptConditions.swift"
            declaration.parent.mkdir(parents=True)
            for value, expected in (("2, 10, 4", "2.10.4"), ("0, 1, 0", "0.1.0"), ("unknown", None)):
                with self.subTest(value=value):
                    declaration.write_text(f"    public static let engineRelease = Self({value})\n", encoding="utf-8")
                    with patch.object(sdk.subprocess, "run"):
                        sdk.stage(engine, compiler, destination)
                    manifest = json.loads((destination / "sdk.json").read_text())
                    self.assertEqual(manifest.get("engineVersion"), expected)
    def test_compiler_discovery_prefers_checked_in_runtime(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            compiler = root / "Sources/gravity-lang"
            marker = compiler / "tools/aot_build.py"
            marker.parent.mkdir(parents=True)
            marker.touch()
            self.assertEqual(sdk.compiler_root(root, None), compiler.resolve())

    def test_compiler_discovery_supports_xcode_build_and_archive_directories(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            engine = root / "engine"
            engine.mkdir()
            derived_data = root / "DerivedData"
            compiler = derived_data / "SourcePackages/checkouts/gravity-lang"
            marker = compiler / "tools/aot_build.py"
            marker.parent.mkdir(parents=True)
            marker.touch()
            for layout in ["Build/Products", "Build/Intermediates.noindex/ArchiveIntermediates/AdaEditor-Standalone/BuildProductsPath"]:
                with self.subTest(layout=layout):
                    build_directory = derived_data / layout
                    build_directory.mkdir(parents=True)
                    with patch.dict("os.environ", {"BUILD_DIR": str(build_directory)}, clear=True):
                        self.assertEqual(sdk.compiler_root(engine, None), compiler.resolve())

    def test_source_sdk_is_self_contained_and_omits_private_build_state(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            engine = root / "engine"
            compiler = root / "compiler"
            saga = root / "SAGA"
            for base, files in [(engine, ["Package.swift", "LICENSE", "Sources/Runtime.swift", "Sources/.build/private", ".git/config", "script/ensure_tint.py", "Demos/Example/binary.glb",
                                          "LegacyShaders/Shaders/old.glsl", "Sources/glslang/Compiler.cpp",
                                          "Sources/SPIRVCompiler/Compiler.cpp", "Sources/SPIRV-Cross/Compiler.cpp"]),
                                (saga, ["Package.swift", "Sources/SAGACompiler/Compiler.swift", "Sources/.build/private", ".git/config",
                                        "web/webgpu.mjs", "web/golden.mjs", "web/node_modules/private"]),
                                (compiler, ["Package.swift", "LICENSE", "src/shared/header.h", "tools/aot_build.py", "binding/Runtime.swift"])]:
                for name in files:
                    path = base / name
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_text(name)
            host = compiler / ("gravity.exe" if os.name == "nt" else "gravity")
            host.write_text("#!/bin/sh\nexit 0\n")
            host.chmod(0o755)
            destination = root / "Moved Studio.app/Contents/Resources/BuildSDK"
            with patch.object(sdk.subprocess, "run"), patch.dict(os.environ, {"ADAENGINE_SAGA_PACKAGE_PATH": ""}):
                sdk.stage(engine, compiler, destination)
            self.assertFalse((destination / "SAGA").exists(), "SDK must not bundle a sibling SAGA checkout by default")
            self.assertNotIn("saga", json.loads((destination / "sdk.json").read_text()))
            with patch.object(sdk.subprocess, "run"), patch.dict(os.environ, {"ADAENGINE_SAGA_PACKAGE_PATH": str(saga)}):
                sdk.stage(engine, compiler, destination)
            manifest = json.loads((destination / "sdk.json").read_text())
            self.assertEqual(manifest["schemaVersion"], 1)
            self.assertEqual(manifest["saga"], "SAGA")
            self.assertTrue((destination / "AdaEngine/Sources/Runtime.swift").is_file())
            self.assertFalse((destination / "AdaEngine/LegacyShaders").exists())
            for target in ("glslang", "SPIRVCompiler", "SPIRV-Cross"):
                self.assertFalse((destination / "AdaEngine/Sources" / target).exists())
            self.assertTrue((destination / "AdaEngine/script/ensure_tint.py").is_file())
            self.assertTrue((destination / "AdaScript" / host.name).is_file())
            self.assertTrue((destination / "AdaScript/LICENSE").is_file())
            self.assertTrue((destination / "SAGA/Package.swift").is_file())
            self.assertTrue((destination / "SAGA/Sources/SAGACompiler/Compiler.swift").is_file())
            self.assertFalse((destination / "SAGA/Sources/.build").exists())
            self.assertTrue((destination / "SAGA/web/webgpu.mjs").is_file(), "The staged SDK must contain the SAGA WebGPU host")
            self.assertTrue((destination / "SAGA/web/golden.mjs").is_file())
            self.assertFalse((destination / "SAGA/web/node_modules").exists())
            self.assertFalse((destination / "AdaEngine/.git").exists())
            self.assertFalse((destination / "AdaEngine/Demos").exists())
            self.assertFalse((destination / "AdaEngine/Sources/.build").exists())
            self.assertFalse((engine / "sdk.json").exists())
            # A second stage replaces the complete SDK without accumulating nested copies.
            with patch.object(sdk.subprocess, "run"):
                sdk.stage(engine, compiler, destination)
            self.assertFalse((destination / "BuildSDK").exists())

    def test_sdk_includes_local_studio_core_package(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            engine = root / "engine"
            compiler = root / "compiler"
            package = engine / "Editor/StudioCore/Package.swift"
            source = package.parent / "Sources/AdaStudioCore/Core.swift"
            source.parent.mkdir(parents=True)
            package.write_text("local package")
            source.write_text("Swift source")
            compiler.mkdir()
            for host in ("gravity", "gravity.exe"):
                executable = compiler / host
                executable.touch()
                executable.chmod(0o755)
            destination = root / "Moved Studio/BuildSDK"
            with patch.object(sdk.subprocess, "run"):
                sdk.stage(engine, compiler, destination)
            staged_package = destination / "AdaEngine/Editor/StudioCore/Package.swift"
            self.assertTrue(staged_package.is_file())
            self.assertEqual(staged_package.read_text(), "local package")
            self.assertTrue((staged_package.parent / "Sources/AdaStudioCore/Core.swift").is_file())

    def test_sdk_keeps_bundled_browser_wasi_runtime(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            engine = root / "engine"
            compiler = root / "compiler"
            shim = Path("Plugins") / "AdaWebExportPlugin" / "BrowserWASIShim" / "dist"
            for relative in (shim / "index.js", shim / "wasi.js", Path("Demos/Project/dist/generated.txt")):
                file = engine / relative
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_text(relative.as_posix())
            compiler.mkdir()
            for host in ("gravity", "gravity.exe"):
                executable = compiler / host
                executable.touch()
                executable.chmod(0o755)
            destination = root / "BuildSDK"
            with patch.object(sdk.subprocess, "run"):
                sdk.stage(engine, compiler, destination)
            staged_engine = destination / "AdaEngine"
            for relative in (shim / "index.js", shim / "wasi.js"):
                self.assertEqual((staged_engine / relative).read_bytes(), (engine / relative).read_bytes())
            self.assertFalse((staged_engine / "Demos/Project/dist").exists())

    def test_android_sdk_keeps_runner_and_saga_sources_after_relocation(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            engine=root/"engine"
            compiler=root/"compiler"
            saga=root/"saga"
            for base, names in [(engine,["Package.swift","Tools/Android/android.py"]),(compiler,["Package.swift","tools/aot_build.py"]),
                                (saga,["Package.swift","Sources/SAGAVulkan/VulkanBackend.swift"])]:
                for name in names:
                    path=base/name
                    path.parent.mkdir(parents=True,exist_ok=True)
                    path.write_text("fixture")
            host=compiler/("gravity.exe" if os.name == "nt" else "gravity")
            host.write_text("#!/bin/sh\nexit 0\n")
            host.chmod(0o755)
            destination=root/"Studio.app/Contents/Resources/BuildSDK"
            with patch.object(sdk.subprocess, "run"), patch.dict(os.environ, {"ADAENGINE_SAGA_PACKAGE_PATH": str(saga)}):
                sdk.stage(engine,compiler,destination)
            moved=root/"Relocated/BuildSDK"
            moved.parent.mkdir()
            destination.rename(moved)
            self.assertTrue((moved/"SAGA/Sources/SAGAVulkan/VulkanBackend.swift").is_file())
            self.assertFalse((moved/"Swan").exists())
            self.assertTrue((moved/"AdaEngine/Tools/Android/android.py").is_file())


if __name__ == "__main__":
    unittest.main()
