"""Opt-in check for expensive Play toolbar updates during a Medival siege."""

import os
import unittest
from pathlib import Path


@unittest.skipUnless(os.getenv("MEDIVAL_TOOLBAR_LOG"), "requires a Medival Window Play stall trace")
class MedivalToolbarTimeTests(unittest.TestCase):
    def test_inventory_does_not_rebuild_the_toolbar(self):
        frames, rebuilds = [], []
        with Path(os.environ["MEDIVAL_TOOLBAR_LOG"]).open(errors="replace") as log:
            for line in log:
                fields = line.rstrip().split("\t")
                if len(fields) < 4 or fields[0] != "ADA_STALL":
                    continue
                if fields[3] == "App.Update.SceneView":
                    frames.append(float(fields[1]))
                if fields[3].startswith("UI.InvalidateContent.ViewTuple<(EditorPlaytestToolbarButton,"):
                    rebuilds.append((float(fields[1]), float(fields[2])))
        self.assertGreater(len(frames), 100)
        self.assertTrue(rebuilds, "the initial toolbar build must be observed")
        cutoff = frames[-1] - 10000
        stalls = [elapsed for t, elapsed in rebuilds if t >= cutoff and elapsed > 16.67]
        self.assertLessEqual(len(stalls), 1, "Repeated toolbar rebuilds exceed a frame")
