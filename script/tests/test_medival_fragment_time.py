"""Release M3 Pro Valley siege, native 2048 × 1400 with HUD and SAGA grouping traces."""

import os
from pathlib import Path
from statistics import median
import unittest


@unittest.skipUnless(os.getenv("MEDIVAL_FRAGMENT_TRACE"), "requires a native Valley siege Metal trace")
class MedivalFragmentTimeTests(unittest.TestCase):
    def test_forward_pass_leaves_time_for_compositing(self):
        main, populated, intervals = set(), set(), {}
        with Path(os.environ["MEDIVAL_FRAGMENT_TRACE"]).open(errors="replace") as log:
            for line in log:
                row = line.rstrip().split("\t")
                if len(row) == 4 and row[0] == "ADA-SAGA" and row[3] == "Main 3d Render Pass":
                    main.add(row[2])
                if len(row) == 8 and row[0] == "SAGA-ENC" and all(v.isdecimal() for v in row[1:]):
                    if int(row[3]) >= 125 and row[4] == "1" and row[3] == row[7]:
                        populated.add(row[1])
                if len(row) == 4 and row[0] == "SAGA-GPU" and row[1].isdecimal():
                    try:
                        elapsed = (float(row[3]) - float(row[2])) * 1000
                    except ValueError:
                        continue
                    if elapsed > 0:
                        intervals[row[1]] = elapsed
        durations = [intervals[key] for key in main.intersection(populated, intervals)]
        self.assertGreaterEqual(len(durations), 500, "insufficient populated forward passes")
        # A command interval includes overlapping work. Never add it to the other passes.
        self.assertLess(median(durations), 12.5, "Forward GPU interval exceeds 75% of a 60 Hz frame")
