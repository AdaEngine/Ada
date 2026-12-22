"""Opt-in regression check using a temporal Medival siege with SAGA grouping traces."""

import os
from pathlib import Path
from statistics import median
import unittest


@unittest.skipUnless(os.getenv("MEDIVAL_TEMPORAL_TRACE"), "requires a temporal Window Play siege trace")
class MedivalTemporalEncoderTests(unittest.TestCase):
    def test_temporal_geometry_stays_grouped(self):
        passes = {"Main 3d Render Pass": set(), "Temporal 3D Motion + Reconstruction": set()}
        counts = {}
        with Path(os.environ["MEDIVAL_TEMPORAL_TRACE"]).open(errors="replace") as log:
            for line in log:
                fields = line.rstrip().split("\t")
                if len(fields) == 4 and fields[0] == "ADA-SAGA" and fields[3] in passes:
                    passes[fields[3]].add(fields[2])
                if len(fields) == 8 and fields[0] == "SAGA-ENC" and all(x.isdecimal() for x in fields[1:]):
                    draws, renders, checks, _, grouped = map(int, fields[3:])
                    if draws >= 90:
                        counts[fields[1]] = (renders, checks, draws - grouped)
        for label, keys in passes.items():
            with self.subTest(label=label):
                batches = [counts[key] for key in keys.intersection(counts)]
                self.assertGreaterEqual(len(batches), 100, "insufficient populated temporal passes")
                costs = tuple(median(series) for series in zip(*batches))
                self.assertEqual(costs, (1, 1, 0), "Compatible temporal draws left the indexed batch")
