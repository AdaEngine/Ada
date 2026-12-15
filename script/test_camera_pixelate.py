import hashlib
import tempfile
import unittest
from pathlib import Path

from script.ada_tools import canvas

FIXTURE = Path("Examples/CanvasShaders/pixelate.gdshader")


class CameraPixelateTests(unittest.TestCase):
    def translate(self, path):
        self.assertTrue(hasattr(canvas, "translate_camera"), "missing camera target")
        return canvas.translate_camera(path)

    def test_pixelate(self):
        spec = Path("specs/032-camera-post-effects/spec.md").read_text(encoding="utf-8")
        self.assertIn(hashlib.sha256(FIXTURE.read_bytes()).hexdigest(), spec)
        with self.assertRaisesRegex(ValueError, "hint_screen_texture"):
            canvas.translate(FIXTURE)
        program = self.translate(FIXTURE)
        self.assertEqual(program, self.translate(FIXTURE))
        self.assertEqual(
            [(u["name"], u["bounds"], u["values"]) for u in program["uniforms"]],
            [
                ("pixel_size", [1, 32], [4]),
                ("palette_steps", [0, 16], [0]),
                ("dither", [], [0]),
            ],
        )
        self.assertFalse(program["usesTime"])
        self.assertIn("fn effect(uv: vec2f)", program["source"])
        self.assertIn("scene(gd_uv)", program["source"])
        self.assertNotIn("canvas_data", program["source"])

    def test_camera_screen_coordinate_and_time(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "screen.gdshader"
            path.write_text(
                "shader_type canvas_item;\n"
                "uniform sampler2D image : hint_screen_texture, filter_nearest, repeat_disable;\n"
                "void fragment() { COLOR = textureLod(image, SCREEN_UV, 0.0) * sin(TIME); }"
            )
            program = self.translate(path)
            self.assertTrue(program["usesTime"])
            self.assertIn("scene(uv)", program["source"])
            self.assertIn("elapsed()", program["source"])

    def test_bad_camera_sources(self):
        fixture = FIXTURE.read_text(encoding="utf-8")
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "bad.gdshader"
            for old, new in [
                ("cell.y * 4", "cell.y * 5"),
                ("cell.y * 4 + cell.x", "pixel_size"),
                ("cell.y * 4 + cell.x", "16"),
                ("cell.y * 4 + cell.x", "cell.y * 4 + cell.x + 1"),
                ("threshold = (BAYER", "cell.x = 8; threshold = (BAYER"),
                ("mod(block, 4.0)", "mod(block, 5.0)"),
                ("BAYER[16]", "BAYER[4096]"),
                ("float[16]", "float[8]"),
                ("filter_nearest", "filter_linear"),
                ("repeat_disable", "repeat_enable"),
                ("uv, 0.0", "uv, 1.0"),
                ("textureLod(screen_texture, uv, 0.0)", "texture(screen_texture, uv)"),
                (
                    "uniform bool",
                    "uniform sampler2D b : hint_screen_texture, filter_nearest, repeat_disable; uniform bool",
                ),
                ("FRAGCOORD.xy", "FRAGCOORD.zw"),
                ("SCREEN_PIXEL_SIZE", "TEXTURE_PIXEL_SIZE"),
                ("void fragment", "void vertex() {} void fragment"),
            ]:
                with self.subTest(new=new):
                    self.assertIn(old, fixture)
                    path.write_text(fixture.replace(old, new), encoding="utf-8")
                    with self.assertRaisesRegex(ValueError, r"bad.gdshader:\d+:\d+:"):
                        self.translate(path)
