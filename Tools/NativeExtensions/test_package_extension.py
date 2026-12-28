import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile


class NativeExtensionPackageTests(unittest.TestCase):
    def test_build_reproducible_package_and_keep_previous_output_on_failure(self):
        command = Path(__file__).with_name("package_extension.py")
        self.assertTrue(command.is_file(), "native extension package builder is unavailable")
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            package = root / "extension"
            library = package / "bin/windows-x64/score_tools.dll"
            library.parent.mkdir(parents=True)
            library.write_bytes(b"fixture dll")
            (package / "native-extension.json").write_text(json.dumps({
                "schemaVersion": 1,
                "id": "example.score-tools",
                "name": "Score Tools",
                "version": "1.0.0",
                "abiVersion": 1,
                "api": "api.json",
                "windowsX64": {"library": "bin/windows-x64/score_tools.dll", "dependencies": []},
            }), encoding="utf-8")
            (package / "api.json").write_text(json.dumps({
                "namespace": "ScoreTools",
                "revision": 1,
                "methods": [{"name": "value", "parameters": [], "result": "int"}],
            }), encoding="utf-8")
            (package / "internal-notes.txt").write_text("outside the manifest allowlist", encoding="utf-8")
            first = root / "first.zip"
            second = root / "second.zip"
            for output in (first, second):
                result = subprocess.run([sys.executable, str(command), str(package), str(output)],
                                        capture_output=True, check=False)
                self.assertEqual(result.returncode, 0, result.stderr)
            archive = first.read_bytes()
            self.assertEqual(archive, second.read_bytes())
            with ZipFile(first) as built:
                self.assertCountEqual(built.namelist(), [
                    "native-extension.json", "api.json", "bin/windows-x64/score_tools.dll",
                ])
                self.assertIsNone(built.testzip())
            library.unlink()
            result = subprocess.run([sys.executable, str(command), str(package), str(first)],
                                    capture_output=True, check=False)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(first.read_bytes(), archive)


if __name__ == "__main__":
    unittest.main()
