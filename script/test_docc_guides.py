"""Check the user-visible links and identities in the real Studio guide catalog."""
import importlib.util
import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("offline", ROOT / "Editor/scripts/update-offline-documentation.py")
OFFLINE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(OFFLINE)


class GuideTests(unittest.TestCase):
    def test_bundled_guides_have_existing_sources(self):
        bundled = json.loads(OFFLINE.OUTPUT.read_text(encoding="utf-8"))
        for guide in bundled:
            with self.subTest(guide=guide["id"]):
                source = ROOT / guide["source"]
                self.assertTrue(source.is_file(), f"Bundled guide points to missing {source}")

    def test_cli_and_studio_references(self):
        articles = OFFLINE.articles()
        guides = {article["id"]: article for article in articles}
        self.assertIn(".docc/Articles/Studio/StudioCLI.md", guides["CLI"]["source"], "CLI needs a DocC source")
        self.assertEqual(len(guides), len(articles))
        self.assertGreaterEqual(len(guides), 62)
        self.assertIn("install latest", str(guides["CLI"]["blocks"]))
        for article in articles:
            self.assertIn(".docc/", article["source"])
            for block in article["blocks"]:
                for link in block.get("links", []):
                    if not link["destination"].startswith(("https:", "http:")):
                        self.assertIn(link["destination"], guides)


if __name__ == "__main__":
    unittest.main()
