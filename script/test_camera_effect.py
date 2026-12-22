import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class CameraTests(unittest.TestCase):
    def test_native(self):
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "native.wesl"
            source.write_text(
                "// @param amount float 1\n"
                "fn effect(uv: vec2f) -> vec4f { return scene(uv) * amount(); }\n",
                encoding="utf-8",
            )
            output = source.with_suffix(".cameraeffect")
            command = [
                sys.executable,
                "ada_tool.py",
                "camera-effect",
                str(source),
                str(output),
            ]
            if baker := os.environ.get("ADA_CANVAS_BAKER"):
                command.extend(["--baker", baker])
            result = subprocess.run(command, capture_output=True, check=False)
            self.assertEqual(
                result.returncode, 0, f"native camera bake {result.stderr!r}"
            )
            saved = output.read_bytes()
            self.assertEqual(json.loads(saved)["program"]["uniforms"][0]["values"], [1])
            source.write_text("fn effect(uv: vec2f) -> vec4f { return missing(); }")
            self.assertNotEqual(
                subprocess.run(command, capture_output=True, check=False).returncode, 0
            )
            self.assertEqual(output.read_bytes(), saved)

    def test_parameters(self):
        from script.ada_tools.camera_effect import native

        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "params.wesl"
            source.write_text(
                "/* /* nested */\n// @param off float 0\n*/\n// @param n int 16777216"
            )
            self.assertEqual(
                [param["name"] for param in native(source)["uniforms"]], ["n"]
            )
            source.write_bytes(b"// header\r// @param yes bool 1\r")
            self.assertEqual([u["name"] for u in native(source)["uniforms"]], ["yes"])
            for integer in [16777217, -16777217]:
                source.write_text(f"// @param n int {integer}")
                with self.assertRaisesRegex(ValueError, "params.wesl:1:1"):
                    native(source)

    def test_reserved_bindings(self):
        from script.ada_tools.camera_effect import native

        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "unsafe.wesl"
            for binding in [
                "@binding(4)",
                "@ group(0)",
                "var < storage, read_write >",
                "@compute",
            ]:
                source.write_text("// header\n" + binding + " var test: f32;")
                with self.assertRaisesRegex(ValueError, "unsafe.wesl:2:1"):
                    native(source)

    def test_helper_location(self):
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "main.wesl"
            helper = Path(folder) / "lib.wesl"
            helper.write_text(
                "// helper\n\nfn gray(c: vec4f) -> vec4f {\n    return wrong(c);\n}"
            )
            source.write_text(
                "import package::lib::gray;\nfn effect(uv: vec2f) -> vec4f { return gray(scene(uv)); }"
            )
            output = source.with_suffix(".cameraeffect")
            command = [
                sys.executable,
                "ada_tool.py",
                "camera-effect",
                str(source),
                str(output),
            ]
            if baker := os.environ.get("ADA_CANVAS_BAKER"):
                command.extend(["--baker", baker])
            result = subprocess.run(command, capture_output=True, check=False)
            self.assertIn(
                b"lib.wesl:4:12:", result.stderr, f"helper location {result.stderr!r}"
            )
            self.assertFalse(output.exists())
