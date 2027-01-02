import json
import tempfile
import unittest
from pathlib import Path

import compare


class SampleTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name) / "sample.json"

    def test_linear_samples_use_individual_iteration_counts(self):
        self.path.write_text(
            json.dumps({"times": [2e6, 6e6, 12e6], "iters": [1, 2, 3]})
        )
        self.assertEqual(compare.summary(self.path)["median_ms"], 3.0)

    def test_invalid_sample_never_turns_into_a_zero_cost(self):
        for iterations, times in (
            ([0], [1]),
            ([], []),
            ([2], [1, 2]),
            ([1], [-1]),
            ([1], [float("nan")]),
            ([True], [42]),
            ([1], [True]),
        ):
            self.path.write_text(json.dumps({"times": times, "iters": iterations}))
            with self.assertRaises(ValueError):
                compare.summary(self.path)

    def test_missing_peer_withholds_comparison(self):
        self.assertIsNone(compare.ratio({"median_ms": 3.0}, None))
        self.assertIsNone(compare.ratio(None, {"median_ms": 1.0}))

    def test_relative_cost_uses_gpui_as_denominator(self):
        self.assertEqual(compare.ratio({"median_ms": 2.0}, {"median_ms": 3.0}), 1.5)

    def test_hover_and_growing_chat_report_drift(self):
        gpui = {
            "draws_with_warmup": 29,
            "gpu_samples_with_warmup": 31,
            "iterations": 24,
            "warmup_actions": 7,
            "counts": [12, 12],
        }
        ada = {"counts": [10, 14]}
        self.assertIn("Draw", compare.diagnostic("hover", gpui, ada))
        gpui["draws_with_warmup"] = 31
        self.assertIn("growth", compare.diagnostic("agent-streaming", gpui, ada))
        self.assertFalse(compare.diagnostic("editor-scroll", gpui, ada))

    def test_incomplete_cycles_or_lost_gpu_samples_are_diagnostic(self):
        gpui = {
            "draws_with_warmup": 641,
            "gpu_samples_with_warmup": 640,
            "iterations": 640,
            "warmup_actions": 1,
            "counts": [32] * 20,
        }
        ada = {"counts": [2] * 20, "start_steps": [0] * 20}
        with self.assertRaisesRegex(ValueError, "phases"):
            compare.validate_phases("window-resize", ada)
        ada["start_steps"] = [index * 2 % 32 for index in range(20)]
        self.assertIn("GPU", compare.diagnostic("window-resize", gpui, ada))
        gpui["gpu_samples_with_warmup"] = 641
        self.assertFalse(compare.diagnostic("window-resize", gpui, ada))

    def test_missing_case_is_kept_in_both_pairs(self):
        root = self.path.parent
        config = {"gpui": compare.REVISION, "cases": ["full-refresh"]}
        (root / "config.json").write_text(json.dumps(config))
        rows = compare.report(root)
        self.assertEqual([row["pair"] for row in rows], [1, 2])
        self.assertTrue(all(row["ratio"] is None and row["notes"] for row in rows))

    def test_failed_or_partial_submission_is_unavailable(self):
        root = self.path.parent
        folder = root / "1" / "ada"
        folder.mkdir(parents=True)
        (folder / "exit.txt").write_text("0")
        incomplete = {
            "iters": [3] * 20,
            "times": [1e6] * 20,
            "submissions": [3] * 19,
            "warmupNS": 1e9,
            "warmupActions": 100,
        }
        (folder / "hover.json").write_text(json.dumps(incomplete))
        with self.assertRaisesRegex(ValueError, "submissions"):
            compare.evidence(root, 1, "ada", "hover")

    def test_headless_log_cannot_validate_real_gpu_samples(self):
        root = self.path.parent
        folder = root / "1" / "ada"
        folder.mkdir(parents=True)
        (folder / "exit.txt").write_text("0")
        (folder / "run.log").write_text("Headless")
        data = {
            "iters": [3] * 20,
            "times": [1e6] * 20,
            "submissions": [3] * 20,
            "warmupNS": 1e9,
            "warmupActions": 127,
        }
        (folder / "hover.json").write_text(json.dumps(data))
        with self.assertRaisesRegex(ValueError, "Vulkan"):
            compare.evidence(root, 1, "ada", "hover")
