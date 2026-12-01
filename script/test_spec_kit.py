"""Exercise the Spec Kit handoff through the contributor CLI in a real checkout."""

import json
import os
from pathlib import Path
import subprocess
import sys

from contribution.repository import document_hash
from test_contribution import RepositoryFixture


ENTRY = Path(__file__).with_name("check_contribution.py").resolve()


class SpecKitTests(RepositoryFixture):
    def command(self, *args, feature=""):
        env = {**os.environ, "SPECIFY_FEATURE_DIRECTORY": feature, "ADA_SPEC_ITEM": ""}
        return subprocess.run([sys.executable, str(ENTRY), "--root", str(self.root), *args],
                              capture_output=True, text=True, encoding="utf-8", env=env)

    def kit(self, action, item="specs/001-first", **kwargs):
        return self.command("spec-kit", action, "--item", item, **kwargs)

    def start(self, item="specs/001-first", kind="feature"):
        result = self.command("spec-kit", "start", "--kind", kind, "--item", item)
        self.assertEqual(result.returncode, 0, result.stderr)
        folder = self.root / item
        folder.mkdir(parents=True, exist_ok=True)
        return folder

    def approve(self, item, digest):
        return self.command("approve-design", "--task", Path(item).name,
                            "--source", "Approval of the fixture design", "--design-sha256", digest)

    def test_feature_must_use_the_reviewed_spec_revision(self):
        item = "specs/001-first"
        design = self.start(item) / "spec.md"
        design.write_text("# Design\nOriginal requirement.\n", encoding="utf-8")
        expected = document_hash(self.root, f"{item}/spec.md")
        self.assertEqual(self.kit("draft").returncode, 0)
        self.assertIn("explicit human approval", self.kit("plan").stderr)
        design.write_text("# Design\nRevised requirement.\n", encoding="utf-8")
        self.assertIn("reviewed revision", self.approve(item, expected).stderr)
        self.assertEqual(self.approve(item, document_hash(self.root, f"{item}/spec.md")).returncode, 0)
        self.assertEqual(self.kit("plan").returncode, 0)
        design.write_text("# Design\nAnother requirement.\n", encoding="utf-8")
        self.assertIn("Design changed", self.kit("plan").stderr)

    def test_work_item_paths_are_contained_and_do_not_follow_the_other_pointer(self):
        self.start("specs/001-first")
        self.start("specs/002-second", "improvement")
        (self.root / ".specify").mkdir()
        (self.root / ".specify/feature.json").write_text(json.dumps({"feature_directory": "specs/002-second"}))
        self.assertIn("specs/001-first", self.kit("path").stdout)
        self.assertIn("different work item", self.kit("path", feature="specs/002-second").stderr)
        for invalid in ("../outside", "specs/../outside", "specs/nested/item", "specs"):
            with self.subTest(invalid=invalid):
                self.assertEqual(self.kit("path", invalid).returncode, 2)

    def test_bug_needs_an_assessment_before_code(self):
        item = ".specify/bugs/repair"
        bug = self.start(item, "bug")
        self.assertIn("assessment.md", self.kit("code", item).stderr)
        report = bug / "assessment.md"
        report.write_text("# Assessment\n- **Result**: contract-change\n", encoding="utf-8")
        self.assertIn("existing contract", self.kit("code", item).stderr)
        report.write_text("# Assessment\nReproduction and scope.\n- **Result**: in-contract\n", encoding="utf-8")
        self.assertEqual(self.kit("code", item).returncode, 0)

    def test_conflicting_analysis_results_block_code(self):
        item = "specs/001-first"
        feature = self.start(item, "improvement")
        (feature / "spec.md").write_text("# Design\nExpected behavior.\n", encoding="utf-8")
        self.assertEqual(self.approve(item, document_hash(self.root, f"{item}/spec.md")).returncode, 0)
        declared = self.command("documentation", "--task", "001-first", "--internal-only-reason", "Internal change")
        self.assertEqual(declared.returncode, 0, declared.stderr)
        (feature / "plan.md").write_text("# Plan\nBehavior and evidence.\n", encoding="utf-8")
        (feature / "tasks.md").write_text("- [ ] T001 Implement the behavior\n", encoding="utf-8")
        report = feature / "analysis.md"
        report.write_text("- **Result**: ready\n- **Result**: blocked\n", encoding="utf-8")
        self.assertIn("blocking Spec Kit analysis", self.kit("code").stderr)
        report.write_text("- **Result**: ready\n", encoding="utf-8")
        analysis_inputs = self.kit("analysis-inputs")
        self.assertEqual(analysis_inputs.returncode, 0, analysis_inputs.stderr)
        recorded = self.command("spec-kit", "record-analysis", "--item", item,
                                "--inputs-sha256", analysis_inputs.stdout.strip())
        self.assertEqual(recorded.returncode, 0, recorded.stderr)
        self.assertEqual(self.kit("code").returncode, 0)
        (feature / "tasks.md").write_text("- [ ] T001 Change the expected behavior\n", encoding="utf-8")
        self.assertIn("analysis is stale", self.kit("code").stderr)
