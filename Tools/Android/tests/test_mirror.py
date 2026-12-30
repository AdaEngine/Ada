"""Exercise the launcher defaults through the production Android manifest writer."""
import importlib.util
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET

HOST = Path(__file__).parents[3] / "Editor/Platforms/Android"
spec = importlib.util.spec_from_file_location("studio", HOST / "studio.py")
studio = importlib.util.module_from_spec(spec)
with patch.object(sys, "path", [str(HOST), *sys.path]):
    spec.loader.exec_module(studio)


class MirrorManifestTests(unittest.TestCase):
    def manifest(self, *options):
        with patch.object(sys, "argv", ["studio.py", "run", "--apk", "existing.apk", *options]), \
                patch.dict(os.environ), patch.object(studio.android, "launch") as launch:
            self.assertEqual(studio.main(), 0)
            args = launch.call_args.args[0]
            studio.android.validate_options(args)
            with tempfile.TemporaryDirectory() as folder:
                path = Path(folder) / "AndroidManifest.xml"
                studio.android.write_manifest(path, args)
                return ET.parse(path).getroot(), args

    def test_mirror_has_its_own_launcher_and_no_studio_callbacks(self):
        manifest, args = self.manifest("--product", "AdaMirror")
        key = studio.android.ANDROID
        self.assertEqual(manifest.get("package"), "org.adaengine.player")
        self.assertEqual(manifest.find("application").get(key + "label"), "Ada Mirror")
        activity = manifest.find("application/activity")
        self.assertEqual(activity.get(key + "name"), "org.adaengine.player.MirrorActivity")
        self.assertEqual(activity.find("meta-data").get(key + "value"), "AdaMirror")
        self.assertEqual(len(activity.findall("intent-filter")), 1)
        self.assertFalse(args.callback_url)
        self.assertNotEqual(args.scratch, self.manifest()[1].scratch)

    def test_studio_retains_its_own_launch_role(self):
        manifest, args = self.manifest()
        self.assertEqual(manifest.get("package"), "org.adaengine.studio")
        self.assertEqual(args.product, "AdaStudioMobile")
        self.assertIn("adaeditor://cloud/callback", args.callback_url)
