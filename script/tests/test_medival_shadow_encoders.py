"""Opt-in Metal pass check for a Release Valley siege with ADAENGINE_SAGA_TRACE_GROUPING=1."""

import os
from pathlib import Path
from statistics import median
import unittest


@unittest.skipUnless(os.getenv("MEDIVAL_SHADOW_TRACE"), "requires a Medival Window Play siege trace")
class MedivalShadowEncoderTests(unittest.TestCase):
    def test_directional_masks_keep_the_shadow_batch(self):
        shadows, counts = set(), {}
        with Path(os.environ["MEDIVAL_SHADOW_TRACE"]).open(errors="replace") as log:
            for line in log:
                fields = line.rstrip().split("\t")
                if len(fields) == 4 and fields[0] == "ADA-SAGA" and fields[3] == "Directional Shadow 3D Pass":
                    shadows.add(fields[2])
                if len(fields) == 8 and fields[0] == "SAGA-ENC" and all(x.isdecimal() for x in fields[1:]):
                    draws, renders, checks, _, grouped = map(int, fields[3:])
                    if draws >= 90:
                        counts[fields[1]] = (renders, checks, draws - grouped)
        batches = [counts[key] for key in shadows.intersection(counts)]
        self.assertGreaterEqual(len(batches), 100, "insufficient populated shadow passes")
        costs = tuple(median(series) for series in zip(*batches))
        self.assertEqual(costs, (1, 1, 0), "Compatible shadow draws left the indexed batch")
