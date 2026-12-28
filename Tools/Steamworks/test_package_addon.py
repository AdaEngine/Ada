import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parent


class SteamworksReleaseTests(unittest.TestCase):
    def test_builds_reproducible_store_zip(self):
        release_command = ROOT / "package_addon.py"
        self.assertTrue(release_command.is_file(), "The Steamworks Store ZIP must have a release command")
        with tempfile.TemporaryDirectory() as temporary:
            route = Path(temporary)
            first = route / "first.zip"
            second = route / "second.zip"
            for output in (first, second):
                result = subprocess.run(
                    [sys.executable, str(release_command), str(output)],
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(result.returncode, 0, result.stderr)

            self.assertEqual(first.read_bytes(), second.read_bytes())
            listing = json.loads((ROOT / "store-metadata.json").read_text(encoding="utf-8"))
            with ZipFile(first) as archive:
                self.assertIsNone(archive.testzip())
                self.assertCountEqual(
                    archive.namelist(),
                    ["runtime-addon.json", "README.md", "LICENSE", "AchievementExample.ada"],
                )
                manifest = json.loads(archive.read("runtime-addon.json"))
                self.assertEqual(manifest, {"schemaVersion": 1, "id": "steamworks", "version": listing["version"]})
                example = archive.read("AchievementExample.ada").decode()
                self.assertIn("Steamworks.unlockAchievement", example)
                self.assertIn("Steamworks.achievementStatus", example)
                self.assertEqual(archive.read("LICENSE"), (ROOT.parents[1] / "LICENSE").read_bytes())


if __name__ == "__main__":
    unittest.main()
