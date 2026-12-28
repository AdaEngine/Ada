import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from zipfile import ZipFile


NATIVE = Path(__file__).resolve().parent
ROOT = NATIVE.parents[2]
INCLUDE = ROOT / "Sources/CAdaNativeExtension/include"


@unittest.skipUnless(os.name == "nt" and shutil.which("cl"), "Requires the Windows x64 MSVC developer environment")
class NativeSteamworksTests(unittest.TestCase):
    def test_release_package_and_game_lifecycle(self):
        with tempfile.TemporaryDirectory(prefix="ada-steam-native-") as work:
            output = Path(work)
            archive = output / "steamworks-native-1.0.0.zip"
            builder = NATIVE / "build_extension.py"
            if not builder.is_file():
                builder = NATIVE.parent / "package_addon.py"
            build = subprocess.run(
                [sys.executable, str(builder), str(archive)],
                capture_output=True, text=True, check=False,
            )
            self.assertTrue(archive.is_file(), f"The Windows build did not produce the Steamworks 1.0.0 ZIP. {build.stderr}")
            self.assertEqual(build.returncode, 0, build.stderr)
            with ZipFile(archive) as package:
                self.assertIn("native-extension.json", package.namelist(), "The Windows Store ZIP must use the native extension manifest")
                manifest = json.loads(package.read("native-extension.json"))
                self.assertEqual(manifest["version"], "1.0.0")
                self.assertEqual(manifest["id"], "adaengine.steamworks")
                self.assertEqual(manifest["windowsX64"]["localDependencies"], ["bin/windows-x64/steam_api64.dll"])
                self.assertNotIn("bin/windows-x64/steam_api64.dll", package.namelist())
                library = output / "ada_steamworks.dll"
                library.write_bytes(package.read(manifest["windowsX64"]["library"]))
            fixture = output / "steam_api64.dll"
            check = output / "adapter_test.exe"
            for arguments in (
                ["/LD", str(NATIVE / "Tests/steam_fixture.c"), f"/Fe:{fixture}"],
                [f"/I{INCLUDE}", str(ROOT / "Sources/CAdaNativeExtension/Windows.c"),
                 str(NATIVE / "Tests/adapter_test.c"), f"/Fe:{check}"],
            ):
                subprocess.run(["cl", "/nologo", "/W4", "/WX", "/std:c11", "/MT", *arguments],
                               cwd=output, check=True, capture_output=True)
            exercised = subprocess.run([str(check), str(fixture), str(library)], capture_output=True, text=True, check=False)
            self.assertEqual(exercised.returncode, 0, exercised.stdout + exercised.stderr)
            self.assertIn("verified native Steamworks lifecycle", exercised.stdout)
