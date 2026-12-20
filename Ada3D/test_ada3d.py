"""Behavior checks with actual on-disk input and command-line output."""

import csv
import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
from argparse import Namespace
from pathlib import Path
from unittest.mock import patch

from ada3d import ROOT, generate, rows


def cli(*args):
    return subprocess.run(
        [sys.executable, str(ROOT / "ada3d.py"), *map(str, args)],
        capture_output=True, text=True, timeout=30, check=False,
    )


class ResearchTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.work = Path(folder.name)

    def test_quarantine_across_splits(self):
        path = self.work / "catalog.csv"
        with path.open("w", newline="", encoding="utf-8") as stream:
            writer = csv.writer(stream)
            writer.writerow((ROOT / "data/catalog.csv").read_text().strip().split(","))
            for key, family, source, permission, split in [
                ("ok", "oak", "oak", "yes", "train"),
                ("copy", "oak", "oak", "yes", "train"),
                ("leak", "pine", "pine", "yes", "train"),
                ("held", "pine", "pine2", "yes", "test"),
                ("unknown", "ash", "ash", "", "train"),
                ("derivative", "oak", "oak2", "yes", "train"),
                ("frozen", "other", "A001", "yes", "train"),
                ("relative", "other", "derivative", "yes", "train"),
            ]:
                data = (ROOT / "benchmark/A001.png").read_bytes() if source == "A001" else source.encode()
                writer.writerow([key, family, hashlib.sha256(data).hexdigest(),
                                 source, "author", "CC0", "signed record", permission, split])
        result = cli("audit", path)
        self.assertEqual(result.returncode, 0, result.stderr)
        report = json.loads(result.stdout)
        self.assertIn("eligible_train", report)
        self.assertEqual(report["eligible_train"], ["ok"])
        self.assertEqual(set(report["excluded"]), {
            "copy", "leak", "held", "unknown", "derivative", "frozen", "relative",
        })

    def test_benchmark(self):
        cases = rows(ROOT / "benchmark/cases.csv")
        self.assertEqual(len(cases), 100)
        self.assertEqual(len({case["brief"] for case in cases}), 100)
        self.assertEqual(len({case["id"] for case in cases}), 100)
        for case in cases:
            self.assertTrue(case["check"])
            self.assertGreater(float(case["height_m"]), 0)
            self.assertGreater(int(case["max_triangles"]), 0)

    def test_compare_missing_failed_unmatched(self):
        for side in ["one", "two"]:
            for case in ["A001", "A002", "A003", "A004"]:
                frozen = hashlib.sha256((ROOT / "benchmark/A001.png").read_bytes()).hexdigest()
                folder = self.work / side / case
                folder.mkdir(parents=True)
                report = {
                    "case": case, "provider": side, "device": "gpu" if case == "A003" else "cpu", "start": "cold",
                    "status": "failed" if case == "A003" else "exported",
                    "error": "out of memory", "elapsed_s": 3,
                    "height_m": {"A001": .65, "A002": .5, "A003": .85, "A004": 1.9}[case],
                    "max_triangles": 8000 if case == "A004" and side == "one" else 12000,
                    "input_sha256": frozen if case == "A001" else ("b" if side == "one" and case == "A002" else "a") * 64,
                }
                (folder / "report.json").write_text(json.dumps(report))
        result = cli("compare", self.work / "one", self.work / "two")
        self.assertEqual(result.returncode, 0, result.stderr)
        summary = json.loads(result.stdout)
        self.assertEqual(summary["paired"], ["A001"])
        self.assertEqual(summary["unpaired"]["A002"], "reference mismatch")
        self.assertEqual(len(summary["unpaired"]), 99)
        self.assertEqual(summary["unpaired"]["A004"], "budget mismatch")
        self.assertEqual(summary["left"]["attempted"], 4)
        self.assertEqual(summary["right"]["failed"]["A003"], "out of memory")
        self.assertEqual(len(summary["left"]["missing"]), 96)
        self.assertIn("one / gpu / cold", summary["left"]["timings"])
        failed = summary["left"]["timings"]["one / gpu / cold"]
        self.assertEqual(failed["attempted"], 1)
        self.assertEqual(failed["failed"], {"A003": "out of memory"})
        self.assertIsNone(failed["p95_s"])

    def test_missing_weights_and_existing_destination(self):
        out = self.work / "trial"
        args = ["generate", "--case", "A001", "--image", ROOT / "benchmark/A001.png",
                "--weights", self.work / "absent", "--out", out]
        result = cli(*args)
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue((out / "report.json").exists(), "failure must be recorded")
        original = (out / "report.json").read_bytes()
        self.assertIn("model.ckpt", json.loads(original)["error"])
        self.assertNotEqual(cli(*args).returncode, 0)
        self.assertEqual((out / "report.json").read_bytes(), original)
        self.assertFalse((out / "model.glb").exists())

    def test_interruption_preserves_evidence(self):
        args = Namespace(case="A001", image=ROOT / "benchmark/A001.png",
                         weights=self.work, out=self.work / "cancelled")
        with patch("inference.run", side_effect=KeyboardInterrupt):
            report = generate(args)
        self.assertEqual(report["status"], "cancelled")
        self.assertTrue((args.out / "report.json").is_file())
        self.assertFalse((args.out / "model.glb").exists())

    def test_empty_input_is_rejected(self):
        image = self.work / "empty.png"
        image.touch()
        args = Namespace(case="A001", image=image, weights=self.work, out=self.work / "empty")
        self.assertIn("nonempty PNG", generate(args)["error"])

    def test_absent_provider(self):
        result = cli("compare", self.work / "one", self.work / "two")
        report = json.loads(result.stdout)
        self.assertFalse(report["left"]["available"])
        self.assertEqual(len(report["unpaired"]), 100)
