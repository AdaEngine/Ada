import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from script.ada_tools.camera_effect import native


class SpriteModuleTests(unittest.TestCase):
    def test_target(self):
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "mixed.wesl"
            sprite = "fn sprite(uv: vec2f, tint: vec4f) -> vec4f { return tint; }"
            camera = "fn effect(uv: vec2f) -> vec4f { return scene(uv); }"
            for body, target in [
                (sprite, "effect"),
                (camera, "sprite"),
                (sprite + "\n" + camera, "sprite"),
                (sprite + "\n" + camera, "effect"),
                ("// " + sprite, "sprite"),
            ]:
                source.write_text(body)
                with self.assertRaisesRegex(ValueError, "mixed.wesl:"):
                    native(source, target=target)

    def test_helper_and_last_good(self):
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "test.wesl"
            helper = Path(folder) / "lib.wesl"
            output = source.with_suffix(".canvasmaterial")
            source.write_text(
                "import package::lib::ice;\n"
                "fn sprite(uv: vec2f, tint: vec4f) -> vec4f {\n"
                "    return ice(sample_sprite(uv) * tint);\n}"
            )
            cmd = [
                sys.executable,
                "ada_tool.py",
                "import-canvas",
                str(source),
                str(output),
            ]
            if baker := os.environ.get("ADA_CANVAS_BAKER"):
                cmd.extend(["--baker", baker])
            helper.write_text("fn ice(c: vec4f) -> vec4f { return c; }")
            good = subprocess.run(cmd, capture_output=True, check=False)
            self.assertEqual(good.returncode, 0, good.stderr)
            previous = output.read_bytes()
            helper.write_text("fn ice(c: vec4f) -> vec4f {\n    return missing(c);\n}")
            result = subprocess.run(cmd, capture_output=True, check=False)
            self.assertIn(b"lib.wesl:2:12:", result.stderr)
            self.assertEqual(output.read_bytes(), previous)
            helper.write_text(
                "@group(3) @binding(0) var tex: texture_2d<f32>;\n"
                "fn ice(c: vec4f) -> vec4f { return c; }"
            )
            self.assertNotEqual(
                subprocess.run(cmd, capture_output=True, check=False).returncode, 0
            )
            self.assertEqual(output.read_bytes(), previous)
