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

    def test_packages_three_targets_without_local_dependencies(self):
        from package_extension import build

        targets = {
            "windowsX64": "bin/windows-x64/example.dll",
            "linuxX64": "bin/linux-x64/libexample.so",
            "androidArm64": "bin/android-arm64/libexample.so",
        }
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            package = root / "extension"
            package.mkdir()
            manifest = {
                "schemaVersion": 1, "id": "example.multi", "name": "Multi", "version": "1.0.0",
                "abiVersion": 2, "api": "api.json",
            }
            for key, path in targets.items():
                manifest[key] = {"library": path, "dependencies": [],
                                 "localDependencies": [{"path": str(Path(path).with_name("libsupport.so")).replace("\\", "/")}]}
                binary = package / path
                binary.parent.mkdir(parents=True)
                binary.write_bytes(key.encode())
            (package / "native-extension.json").write_text(json.dumps(manifest), encoding="utf-8")
            (package / "api.json").write_text("{}", encoding="utf-8")
            with ZipFile(self._build(build, package, root / "multi.zip")) as archive:
                self.assertCountEqual(archive.namelist(), ["native-extension.json", "api.json", *targets.values()])

    @staticmethod
    def _build(build, package, output):
        build(package, output)
        return output


if __name__ == "__main__":
    unittest.main()
