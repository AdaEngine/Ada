"""Exercise the shared Spec Kit Python setup on a disposable project."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

from contribution import adapters


PROJECT = Path(__file__).resolve().parents[1]


class SpecKitAssetTests(unittest.TestCase):
    def test_existing_item_path_preflight_rejects_artifact_links(self):
        with tempfile.TemporaryDirectory(prefix="ada linked spec ") as temporary:
            root = Path(temporary)
            artifact = root / "specs/001-linked/checklists/requirements.md"
            artifact.parent.mkdir(parents=True)
            outside = root / "original.md"
            outside.write_text("# Original\n", encoding="utf-8")
            try:
                artifact.symlink_to(outside)
            except OSError as error:
                self.skipTest(f"Creating symlinks requires a host capability: {error}")
            (root / ".agents").mkdir()
            shutil.copyfile(PROJECT / ".agents/validation.json", root / ".agents/validation.json")
            env = {**os.environ, "SPECIFY_FEATURE_DIRECTORY": "", "SPECIFY_INIT_DIR": "", "ADA_SPEC_ITEM": ""}
            result = subprocess.run([sys.executable, str(PROJECT / "script/check_contribution.py"),
                                     "--root", str(root), "spec-kit", "path", "--item", "specs/001-linked"],
                                    capture_output=True, encoding="utf-8", env=env)
            self.assertEqual(result.returncode, 2)
            self.assertIn("symlink or junction", result.stderr)
            self.assertEqual(outside.read_text(encoding="utf-8"), "# Original\n")

    def test_scaffold_reads_the_ada_tasks_template_and_uses_the_explicit_item(self):
        with tempfile.TemporaryDirectory(prefix="ada spec kit ") as temporary:
            root = Path(temporary)
            shutil.copytree(PROJECT / ".specify/scripts/python", root / ".specify/scripts/python",
                            ignore=shutil.ignore_patterns("__pycache__"))
            shutil.copytree(PROJECT / ".specify/templates", root / ".specify/templates")
            item = root / "specs/001-asset-probe"
            item.mkdir(parents=True)
            (item / "spec.md").write_text("# Feature spec\n", encoding="utf-8")
            (root / ".specify/feature.json").write_text('{"feature_directory": "specs/002-other"}', encoding="utf-8")
            environment = {**os.environ, "SPECIFY_FEATURE_DIRECTORY": item.as_posix(), "SPECIFY_INIT_DIR": ""}
            # The bundled Python resolver must also work before the contributor has installed Specify.
            environment["PATH"] = str(Path(temporary) / "no-tools")

            def scaffold(name):
                result = subprocess.run([sys.executable, f".specify/scripts/python/{name}.py", "--json"],
                                        cwd=root, env=environment, capture_output=True, encoding="utf-8", check=True)
                return json.loads(result.stdout)

            self.assertEqual(Path(scaffold("setup_plan")["IMPL_PLAN"]), item / "plan.md")
            result = scaffold("setup_tasks")
            self.assertEqual(Path(result["FEATURE_DIR"]), item)
            self.assertIn("record Red", result["TASKS_TEMPLATE_CONTENT"])
            self.assertFalse((root / "specs/002-other").exists())

    def test_spec_designs_use_the_existing_english_content_check(self):
        with tempfile.TemporaryDirectory(prefix="ada spec content ") as temporary:
            root = Path(temporary)
            relative = "specs/001-content/spec.md"
            spec = root / relative
            spec.parent.mkdir(parents=True)
            spec.write_text("# Design\nExpected behavior.\n", encoding="utf-8")
            self.assertFalse(adapters.content(root, [relative]))
            spec.write_text("# Проект\nОжидаемое поведение.\n", encoding="utf-8")
            self.assertTrue(adapters.content(root, [relative]))
