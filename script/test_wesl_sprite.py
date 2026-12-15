import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class SpriteWESLTests(unittest.TestCase):
    def test_import(self):
        with tempfile.TemporaryDirectory() as root:
            out = Path(root) / "frost.canvasmaterial"
            cmd = [
                sys.executable,
                "ada_tool.py",
                "import-canvas",
                "Examples/CanvasShaders/frost.wesl",
                str(out),
            ]
            if baker := os.environ.get("ADA_CANVAS_BAKER"):
                cmd.extend(["--baker", baker])
            result = subprocess.run(cmd, capture_output=True, check=False)
            self.assertEqual(result.returncode, 0, f"WESL sprite import {result.stderr!r}")
            payload = json.loads(out.read_bytes())
            self.assertEqual(len(payload["fragments"]), 2)
            self.assertEqual(payload["program"]["uniforms"][0]["name"], "amount")
