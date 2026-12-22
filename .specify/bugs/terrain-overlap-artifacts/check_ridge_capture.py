"""Verify the grazing-angle sun contribution in the recorded terrain scene."""

import sys
import unittest
from pathlib import Path

from PIL import Image


def load_rgb(path):
    with Image.open(path) as image:
        if image.size != (1280, 720):
            raise ValueError(f"{path} has unexpected dimensions {image.size}")
        return image.convert("RGB").get_flattened_data()


class GrazingTerrainCapture(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.albedo = load_rgb(cls.directory / "albedo.png")
        cls.before = load_rgb(cls.directory / "before.png")
        cls.ambient = load_rgb(cls.directory / "zero-sun.png")
        cls.candidate = load_rgb(cls.directory / "candidate.png")

    def test_sun_reaches_ridges(self):
        band = [
            index
            for index, (surface, lit, unlit) in enumerate(zip(self.albedo, self.before, self.ambient))
            if surface[1] > 100 and lit[0] < 35 and lit[1] < 55 and lit == unlit
        ]
        total = len(band)
        self.assertEqual(total, 622, "The baseline fixture must match the captured scene")
        restored = sum(self.candidate[index][1] > self.ambient[index][1] + 8 for index in band)
        self.assertGreaterEqual(
            restored, 0.95 * total,
            f"Direct sun missing at the ridge: restored {restored}/{total} pixels",
        )
        print(f"Restored direct sun at {restored}/{total} ridge pixels")

    def test_rest_of_frame_stays_stable(self):
        changed = sum(
            max(abs(a - b) for a, b in zip(before, after)) > 2
            for before, after in zip(self.before, self.candidate)
        )
        self.assertLess(changed, 0.005 * len(self.before))
        self.assertEqual(self.before[:1280], self.candidate[:1280], "The sky row must match")


if __name__ == "__main__":
    GrazingTerrainCapture.directory = Path(sys.argv.pop(1))
    unittest.main()
