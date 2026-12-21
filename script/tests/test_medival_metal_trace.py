"""Check an Ada Studio Product Play Valley siege trace captured with
ADAENGINE_SAGA_TRACE_GROUPING=1 and ADAENGINE_VIEWPORT_LATENCY_TRACE=1.
"""

import os
from pathlib import Path
from statistics import median
import unittest


class MedivalMetalTraceTests(unittest.TestCase):
    @unittest.skipUnless(os.environ.get("MEDIVAL_METAL_TRACE"), "requires a Valley siege trace")
    def test_geometry_encoders(self):
        main_passes = set()
        counts = {}
        for line in Path(os.environ["MEDIVAL_METAL_TRACE"]).read_text().splitlines():
            fields = line.split("\t")
            if len(fields) == 4 and fields[0] == "ADA-SAGA" and fields[3] == "Main 3d Render Pass":
                main_passes.add(fields[2])
            if len(fields) == 8 and fields[0] == "SAGA-ENC" and int(fields[3]) >= 100:
                counts[fields[1]] = (int(fields[4]), int(fields[5]))
        frames = [counts[key] for key in main_passes.intersection(counts)]
        self.assertGreaterEqual(len(frames), 100, "insufficient populated game frames")
        self.assertEqual(median(max(pair) for pair in frames), 1, "Valley geometry split across encoders")


if __name__ == "__main__":
    unittest.main()
