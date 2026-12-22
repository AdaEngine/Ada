"""Opt-in Release regression against the engine stall probe during a Valley siege."""

import os
import statistics
import unittest
from pathlib import Path


@unittest.skipUnless(os.getenv("MEDIVAL_SCENE_STALL_LOG"), "requires a Medival Window Play stall trace")
class MedivalSceneTimeTests(unittest.TestCase):
    def test_steady_scene_skips_repeated_import_checks(self):
        # Record with ADAENGINE_STALL_THRESHOLD_MS=0.16. Systems below the
        # logging threshold are charged the full threshold, including skipped work.
        frames, imports = [], []
        with Path(os.environ["MEDIVAL_SCENE_STALL_LOG"]).open(errors="replace") as log:
            for line in log:
                fields = line.rstrip().split("\t")
                if len(fields) < 4 or fields[0] != "ADA_STALL":
                    continue
                if fields[3] == "App.Update.SceneView":
                    frames.append(float(fields[1]))
                if fields[3] == "System.SceneView.preUpdate.AdaScene.Model3DSourceSystem":
                    imports.append((float(fields[1]), float(fields[2])))
        self.assertGreater(len(frames), 100)
        self.assertTrue(imports, "the initial source load must be observed")
        cutoff = frames[-1] - 10000
        count = sum(t >= cutoff for t in frames)
        checks = [elapsed for t, elapsed in imports if t >= cutoff]
        checks.extend([0.16] * (count - len(checks)))
        self.assertLess(statistics.median(checks), 1.0, "Repeated model source checks exceed 1 ms")
