"""The measurement harness must never report a speedup for less work."""

import math
import unittest
from dataclasses import replace

from results import Comparison, Sample, Series
from run import game_oracle, summarize, validate


class OracleTests(unittest.TestCase):
    def setUp(self):
        self.first = Sample("vm", "fresh", 1, 21, 6, 1.0, 0, 0.0)
        self.second = replace(self.first, index=2, result=28, work=7)
        self.expected = ((21, 6), (28, 7))

    def checked(self, *rows):
        return Series("vm", "fresh", self.expected, rows)

    def test_control(self):
        self.assertEqual(self.checked(self.first, self.second).samples[1].work, 7)

    def test_corrupt_oracle(self):
        with self.assertRaisesRegex(ValueError, "result"):
            self.checked(self.first, replace(self.second, result=27))

    def test_skipped_work(self):
        with self.assertRaisesRegex(ValueError, "work"):
            self.checked(self.first, replace(self.second, work=6))

    def test_wrong_identity(self):
        for changed in ({"backend": "aot"}, {"case": "scalar"}, {"index": 1}):
            with self.subTest(changed=changed), self.assertRaises(ValueError):
                self.checked(self.first, replace(self.second, **changed))

    def test_missing_and_extra(self):
        for rows in ((), (self.first,), (self.first, self.second, self.second)):
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                self.checked(*rows)

    def test_invalid_times(self):
        for ms in (-1, math.nan, math.inf):
            with self.subTest(ms=ms), self.assertRaises(ValueError):
                self.checked(self.first, replace(self.second, ms=ms))

class ComparisonTests(unittest.TestCase):
    def compare(self, old, new, baseline=(10, 10.1, 10.2), replay=(10, 10, 10)):
        return Comparison(tuple(baseline), tuple(replay), tuple(old), tuple(new))

    def test_baseline_noise(self):
        comparison = self.compare([10] * 3, [9.9] * 3)
        self.assertAlmostEqual(comparison.noise, 0.2)
        self.assertEqual(comparison.verdict, "inconclusive")

    def test_replay_drift(self):
        comparison = self.compare([8] * 3, [7] * 3, replay=[8] * 3)
        self.assertAlmostEqual(comparison.noise, 2.1)
        self.assertEqual(comparison.verdict, "inconclusive")

    def test_disagreeing_blocks(self):
        self.assertEqual(self.compare([10] * 3, [9, 8, 11]).verdict, "inconclusive")

    def test_improvement_and_regression(self):
        faster = self.compare([10] * 3, [9, 8, 7])
        self.assertEqual((faster.delta, faster.saved, faster.verdict), (-2, 20, "lower"))
        slower = self.compare([10] * 3, [11] * 3)
        self.assertEqual((slower.delta, slower.saved, slower.verdict), (1, -10, "higher"))

    def test_zero_and_incomplete(self):
        self.assertIsNone(self.compare([0] * 3, [1] * 3).saved)
        with self.assertRaises(ValueError):
            self.compare([10] * 3, [1, 1])


class EvidenceTests(unittest.TestCase):
    def setUp(self):
        self.row = {"backend": "vm", "case": "scalar", "index": "1", "result": "5000050000", "work": "100000",
                    "ms": "5.1", "collections": "2", "gc_ms": "0.5", "pauses": "0.2|0.3", "reset_ms": "0.0"}

    def test_bad_pause_breakdown(self):
        for changed in ({"collections": "1"}, {"gc_ms": "0.4"}, {"pauses": "0.2|nan"}):
            with self.subTest(changed=changed), self.assertRaises(ValueError):
                validate([self.row | changed], "vm", "scalar", 0, 1)

    def test_negative_oracle_reaches_sample_check(self):
        with self.assertRaisesRegex(ValueError, "result"):
            validate([self.row], "vm", "scalar", 0, 1, corrupt=True)

    def test_missing_diagnostic_counters(self):
        logs = [f"memory,{phase},10,12,15,17" for phase in ("before", "active", "after")]
        with self.assertRaisesRegex(ValueError, "allocation"):
            summarize([self.row], logs, "vm", diagnostic=True)

    def test_separate_native_and_managed_allocations(self):
        logs = [f"memory,{phase},10,12,15,17" for phase in ("before", "active", "after")]
        native = self.row | {"backend": "aot", "pauses": "", "collections": "0", "gc_ms": "0"}
        with self.assertRaisesRegex(ValueError, "allocation"):
            summarize([native], logs + ["native_storage,-1,-1"], "aot")

    def test_trace_and_scene_installation(self):
        frames = list(game_oracle("swaps", 1120))
        self.assertEqual(frames[0], (7380, 120, 0, 0))
        self.assertEqual([frame[2] for frame in frames[:4]], [0, 1, 2, 8])
        self.assertEqual(frames[129][3], 1)
        self.assertEqual(frames[-1][3], 100)
        self.assertEqual(frames[129][0] - frames[128][0], 120 * 121 // 2 + 120 * 2)
        self.assertEqual(next(game_oracle("read", 1))[1], 512)

    def test_retired_region_has_no_storage(self):
        logs = [f"memory,{phase},10,12,15,17" for phase in ("before", "active", "after")]
        for stale in ("active,frameLive", "after,live", "after,reserved", "after,roots"):
            with self.subTest(field=stale), self.assertRaisesRegex(ValueError, "Unreleased"):
                summarize([self.row], [*logs, f"region,{stale},1"], "vm")
        metrics = summarize([self.row], [*logs, "region,active,peak,48", "region,after,live,0"], "vm")
        self.assertEqual(metrics["region_active_peak"], 48)
        self.assertEqual(metrics["region_after_live"], 0)
