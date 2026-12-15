import hashlib
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class CanvasTests(unittest.TestCase):
    def test_source_and_metadata(self):
        from script.ada_tools.canvas import translate

        folder = Path("Examples/CanvasShaders")
        path = folder / "sprite_outline.gdshader"
        provenance = Path("specs/031-godot-canvas-shader-import/research.md").read_text(
            encoding="utf-8"
        )
        self.assertIn(hashlib.sha256(path.read_bytes()).hexdigest(), provenance)
        result = translate(path)
        self.assertEqual(result, translate(path))
        width, color, inside, pattern = result["uniforms"]
        self.assertEqual(width["bounds"], [1, 8])
        self.assertEqual(color["hint"], "source_color")
        self.assertEqual(inside["values"], [0])
        self.assertEqual(pattern["labels"], ["Diamond", "Circle", "Square"])
        self.assertFalse(result["usesTime"])
        self.assertTrue(translate(folder / "tint.gdshader")["usesTime"])

    @unittest.skipUnless(
        os.environ.get("ADA_CANVAS_BAKER"), "Requires the native SAGA baker"
    )
    def test_saga_replacement(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path("Examples/CanvasShaders")
            path = Path(directory) / "outline.canvasmaterial"
            source = Path(directory) / "sprite_outline.gdshader"
            source.write_bytes((folder / source.name).read_bytes())
            cmd = [
                sys.executable,
                "ada_tool.py",
                "import-canvas",
                source,
                path,
                "--baker",
                os.environ["ADA_CANVAS_BAKER"],
            ]
            subprocess.run(cmd, check=True)
            data = path.read_bytes()
            self.assertEqual(data, (folder / "GameAssets" / path.name).read_bytes())
            source.write_text(
                "shader_type canvas_item;\nvoid fragment() { COLOR = true; }"
            )
            result = subprocess.run(cmd, capture_output=True, text=True, check=False)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("sprite_outline.gdshader:2:19:", result.stderr)
            self.assertEqual(data, path.read_bytes())
            source.write_text(
                "shader_type canvas_item;\nvoid fragment() { COLOR.rgb = vec3(1.0); }"
            )
            subprocess.run(cmd, check=True)
            self.assertNotEqual(data, path.read_bytes())

    @unittest.skipUnless(
        os.environ.get("ADA_CANVAS_BAKER"), "Requires the native SAGA baker"
    )
    def test_declaration_locations(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "sample.gdshader"
            target = source.with_suffix(".canvasmaterial")
            for declaration, column in [
                ("void vertex(){VERTEX=vec2(0.0);}", 6),
                ("const bool bad = 1.0;", 1),
            ]:
                with self.subTest(declaration=declaration):
                    source.write_text(
                        f"shader_type canvas_item;\n{declaration}\nvoid fragment(){{}}"
                    )
                    result = subprocess.run(
                        [
                            sys.executable,
                            "ada_tool.py",
                            "import-canvas",
                            source,
                            target,
                            "--baker",
                            os.environ["ADA_CANVAS_BAKER"],
                        ],
                        capture_output=True,
                        text=True,
                        check=False,
                    )
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(f"sample.gdshader:2:{column}:", result.stderr)
                    self.assertFalse(target.exists())

    def test_unbounded_disjunction(self):
        from script.ada_tools.canvas import translate

        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "unsafe.gdshader"
            path.write_text(
                "shader_type canvas_item;\nuniform int w : hint_range(1,8) = 2;\n"
                "void fragment() { for(int i=-w; i<=w && true || true; i++) {} }"
            )
            with self.assertRaisesRegex(ValueError, "unsafe.gdshader:3:"):
                translate(path)

    def test_bounds(self):
        from script.ada_tools.canvas import translate

        source = Path("Examples/CanvasShaders/sprite_outline.gdshader").read_text(
            encoding="utf-8"
        )
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "unsafe.gdshader"
            for bad in [
                source.replace("1, 8", "1, 9"),
                source.replace("x++", "x--"),
                source.replace("edge = true;", "x = 0;"),
                source.replace("hint_range", "bad_hint"),
                " " * 65537,
                source.replace("fragment()", "fragment("),
            ]:
                path.write_bytes(bad.encode())
                with self.assertRaisesRegex(ValueError, "unsafe.gdshader:"):
                    translate(path)

    def test_rejection(self):
        with tempfile.TemporaryDirectory() as directory:
            src = Path(directory) / "bad.gdshader"
            output = src.with_suffix(".canvasmaterial")
            for code, reason in [
                (
                    "uniform sampler2D screen : hint_screen_texture;",
                    "hint_screen_texture",
                ),
                ("void light() {}", "light"),
                ("void fragment(){while(true){}}", "while"),
                ("void fragment(){COLOR = SCREEN_UV;}", "SCREEN_UV"),
                ('#include "x"', "#"),
                ("void fragment(){for(int i=0;i<99;i++){}}", "for"),
            ]:
                src.write_text("shader_type canvas_item;\n" + code)
                result = subprocess.run(
                    [sys.executable, "ada_tool.py", "import-canvas", src, output],
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(
                    f"bad.gdshader:2:{code.index(reason) + 1}:", result.stderr
                )
                self.assertIn(reason, result.stderr)
                if output.exists():
                    self.assertEqual(output.read_bytes(), b"last good")
                else:
                    self.assertEqual(reason, "hint_screen_texture")
                    output.write_bytes(b"last good")
