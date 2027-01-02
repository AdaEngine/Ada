"""Run against the AdaScriptGeneratorTool executable selected by the build."""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path


@unittest.skipUnless(os.environ.get("ADA_SCRIPT_GENERATOR"), "Set ADA_SCRIPT_GENERATOR to the built tool")
class LifetimeGeneratorTests(unittest.TestCase):
    def test_validate_before_replacing_generated_source(self):
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            script = folder / "Game.ada"
            output = folder / "Generated.swift"
            command = [
                os.environ["ADA_SCRIPT_GENERATOR"], "--output", output, "--root", folder,
                "--module-name", "LifetimeGame", script,
            ]
            script.write_text("func read(data: @borrow [Int]) -> Int { return data[0]; }", encoding="utf-8")
            valid = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(valid.returncode, 0, valid.stderr)
            before = output.read_bytes()
            self.assertIn(b"@borrow", before)
            for invalid in (
                "func read(data: @borrow [Int]) -> Int { data[0] = 4; return data[0]; }",
                "func read(call: @noescape () -> Int) -> Int { var escape = call; return 0; }",
                "func read() -> [Int] { @frame var x = [1]; return x; }",
                "@scene var x = [1]; func read() -> [Int] { return x; }",
            ):
                with self.subTest(source=invalid):
                    script.write_text(invalid, encoding="utf-8")
                    result = subprocess.run(command, capture_output=True, text=True, check=False)
                    self.assertNotEqual(result.returncode, 0, invalid)
                    self.assertIn("Game.ada:1:", result.stderr)
                    self.assertIn("lifetime.", result.stderr)
                    self.assertEqual(output.read_bytes(), before)


if __name__ == "__main__":
    unittest.main()
