"""Run with the same Khronos headers and Windows SDK used by the game."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


class OpenXRFrames(unittest.TestCase):
    def test_return_every_waited_image_and_never_submit_half_a_pair(self):
        root = Path(__file__).resolve().parents[3]
        source = root / "Sources/COpenXR"
        with tempfile.TemporaryDirectory() as output:
            exe = Path(output) / "frames.exe"
            subprocess.run([
                "clang", "-I", source, "-I", source / "include",
                "-I", root / ".build-tools/sdk/windows/include",
                "-I", Path(os.environ["VULKAN_SDK"]) / "Include",
                source / "Runtime.c", source / "Input.c", source / "Hands.c",
                Path(__file__).with_name("frames.c"), "-o", exe,
            ], cwd=output, check=True)
            result = subprocess.run([exe], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
