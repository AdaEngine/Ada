"""Check the contents of the six installable source plugin archives."""

import json
from pathlib import Path
import tempfile
import unittest
import zipfile

from package_sources import EXAMPLES, HERE, package


class SourcePackages(unittest.TestCase):
    def test_only_declared_entry_and_designer_sources_ship(self):
        identities = set()
        with tempfile.TemporaryDirectory() as output:
            for name in EXAMPLES:
                with self.subTest(plugin=name):
                    package(name, Path(output))
                    with zipfile.ZipFile(Path(output) / (name + ".zip")) as archive:
                        manifest = json.loads(archive.read("plugin.json"))
                        self.assertEqual(manifest["version"], 3)
                        self.assertNotIn(manifest["id"], identities)
                        identities.add(manifest["id"])
                        entry = manifest["system"]["entry"]
                        expected = ["plugin.json", entry]
                        if manifest["system"]["kind"] == "panel":
                            expected.append("Sources/Panel.ui")
                        self.assertCountEqual(archive.namelist(), expected)
                        for member in expected:
                            self.assertEqual(archive.read(member), (HERE / name / member).read_bytes())
                        source = archive.read(entry).decode("utf-8")
                        self.assertIn(f'id: "{manifest["id"]}"', source)
                        self.assertIn("api: 5", source)
