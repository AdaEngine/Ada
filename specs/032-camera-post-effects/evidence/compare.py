"""Compare every channel of actual Godot screenshots and Ada's SAGA readbacks."""

import sys
from itertools import product
from pathlib import Path

from PIL import Image, ImageChops


def readback(folder, name):
    return Image.frombytes(
        "RGBA", (67, 35), (folder / f"{name}.bgra").read_bytes(), "raw", "BGRA"
    )


def compare(folder, reference):
    count = 0
    exact = 0
    outside = 0
    for block, steps, dither in product((1, 3, 4, 32), (0, 1, 4, 16), (0, 1)):
        name = f"pixel-{block}-{steps}-{dither}"
        frame = readback(folder, name)
        with Image.open(reference / f"{name}.png") as image:
            delta = ImageChops.difference(frame, image.convert("RGBA"))
        for index in range(67 * 35):
            x, y = index % 67, index // 67
            error = max(delta.getpixel((x, y)))
            count += 1
            exact += error == 0
            if error > 2:
                outside += 1
                print(f"{name} ({x}, {y}) max channel error {error}")
    print(f"{exact}/{count} identical pixels, {outside} outside 2/255")
    return int(outside != 0)


if __name__ == "__main__":
    sys.exit(compare(Path(sys.argv[1]), Path(sys.argv[2])))
