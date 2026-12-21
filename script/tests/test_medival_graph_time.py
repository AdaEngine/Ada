"""Measure geometry encoding on a Release trace of the 2048 × 1400 Valley siege."""

import os
import statistics
import unittest
from pathlib import Path


@unittest.skipUnless(os.getenv("MEDIVAL_GRAPH_STALL_LOG"), "requires a Medival Window Play stall trace")
class MedivalGraphTimeTests(unittest.TestCase):
    def test_graph_cache_hits_keep_encoding_within_budget(self):
        draws = []
        with Path(os.environ["MEDIVAL_GRAPH_STALL_LOG"]).open(errors="replace") as log:
            for line in log:
                fields = line.rstrip().split("\t")
                if len(fields) == 6 and fields[0] == "ADA_STALL" and fields[3] == "Main3D.EncodeDraws":
                    draws.append((float(fields[1]), float(fields[2])))
        self.assertGreater(len(draws), 100)
        steady = [elapsed for t, elapsed in draws if t > draws[-1][0] - 10000]
        self.assertLess(statistics.median(steady), 2.0, "Graph material draw encoding exceeds 2 ms")
