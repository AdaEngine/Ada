"""Check the production sources and dependencies staged for GPU validation."""
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class GPUValidationPackageTests(unittest.TestCase):
    def test_baker_stays_in_its_package(self):
        root = Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory() as temporary:
            package = Path(temporary) / "validation"
            subprocess.run(
                [sys.executable, str(root / "script/shader_graph_validation_package.py"), str(package)],
                check=True,
                capture_output=True,
                cwd=root,
            )
            sources = package / "Sources"
            self.assertFalse(any(sources.rglob("AdaShaderGraphBaker.swift")), "The real baker must be built in AdaEngine")
            for source in (
                root / "Plugins/AdaShaderGraphBaker/ShaderGraphBakeVariants.swift",
                root / "Plugins/AdaWebExportPlugin/WebExportSupport.swift",
            ):
                self.assertEqual((sources / "ShaderGraphValidationSupport" / source.name).read_bytes(), source.read_bytes())
            tests = package / "Tests/ShaderGraphValidationTests"
            for name in ("ShaderGraphBakerTests.swift", "WebExportSupportTests.swift"):
                self.assertIn("@testable import ShaderGraphValidationSupport", (tests / name).read_text(encoding="utf-8"))
            runner = (root / "script/shader_graph_apple_validation.sh").read_text(encoding="utf-8")
            self.assertIn("--product AdaShaderGraphBaker", runner)
            self.assertIn('ADAENGINE_SHADER_GRAPH_BAKER="$bin/AdaShaderGraphBaker"', runner)

    def test_stages_the_geometry_regression_and_its_windows_module(self):
        root = Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory() as temporary:
            package = Path(temporary) / "validation"
            subprocess.run(
                [sys.executable, str(root / "script/gpu_validation_package.py"), str(package)],
                check=True,
                capture_output=True,
                cwd=root,
                env={**os.environ, "ADAENGINE_GLASS_GPU_SMOKE": "0", "ADAENGINE_VIEWPORT_OVERLAY_GPU": "0"},
            )
            source = root / "Tests/AdaUITests/UIShapeGeometryTests.swift"
            staged = package / "Tests/RenderingValidationTests" / source.name
            self.assertEqual(staged.read_bytes(), source.read_bytes())
            manifest = (package / "Package.swift").read_text(encoding="utf-8")
            self.assertIn('.product(name: "AdaUI", package: "AdaEngine", condition: .when(platforms: [.windows]))', manifest)

    def test_stages_glass_and_viewport_overlay_with_their_native_modules(self):
        root = Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory() as temporary:
            package = Path(temporary) / "validation"
            command = [sys.executable, str(root / "script/gpu_validation_package.py"), str(package)]
            smoke_flags = {"ADAENGINE_GLASS_GPU_SMOKE": "1", "ADAENGINE_VIEWPORT_OVERLAY_GPU": "1"}
            subprocess.run(command, check=True, capture_output=True, cwd=root, env={**os.environ, **smoke_flags})
            sources = [
                root / "Tests/AdaUITests/GlassMetalRenderingTests.swift",
                root / "Tests/AdaEngineTests/SceneViewUIOverlayTests.swift",
            ]
            staged = package / "Tests/RenderingValidationTests"
            for source in sources:
                self.assertEqual((staged / source.name).read_bytes(), source.read_bytes())
            manifest = (package / "Package.swift").read_text(encoding="utf-8")
            for module in ("AdaUI", "AdaEngine", "AdaInput"):
                self.assertIn(f'.product(name: "{module}", package: "AdaEngine")', manifest)

            overlay_only = {**smoke_flags, "ADAENGINE_GLASS_GPU_SMOKE": "0"}
            subprocess.run(command, check=True, capture_output=True, cwd=root, env={**os.environ, **overlay_only})
            self.assertFalse((staged / sources[0].name).exists())
            self.assertEqual((staged / sources[1].name).read_bytes(), sources[1].read_bytes())
            manifest = (package / "Package.swift").read_text(encoding="utf-8")
            self.assertIn('.product(name: "AdaUI", package: "AdaEngine")', manifest)

            disabled_flags = {name: "0" for name in smoke_flags}
            subprocess.run(command, check=True, capture_output=True, cwd=root, env={**os.environ, **disabled_flags})
            for source in sources:
                self.assertFalse((staged / source.name).exists())


if __name__ == "__main__":
    unittest.main()
