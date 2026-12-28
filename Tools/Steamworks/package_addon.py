#!/usr/bin/env python3
"""Build the declarative Steamworks addon ZIP for Ada Asset Store."""

import argparse
import hashlib
import os
import tempfile
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

HERE = Path(__file__).resolve().parent
FILES = {
    "runtime-addon.json": HERE / "runtime-addon.json",
    "README.md": HERE / "README.md",
    "LICENSE": HERE.parents[1] / "LICENSE",
    "AchievementExample.ada": HERE / "AchievementExample.ada",
}


def build(output: Path) -> str:
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".steamworks-", dir=output.parent) as directory:
        staged = Path(directory) / "addon.zip"
        with ZipFile(staged, "w") as archive:
            for name, source in FILES.items():
                entry = ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0))
                entry.create_system = 3
                entry.external_attr = 0o100644 << 16
                archive.writestr(entry, source.read_bytes(), compress_type=ZIP_DEFLATED, compresslevel=6)
        digest = hashlib.sha256(staged.read_bytes()).hexdigest()
        os.replace(staged, output)
    return digest


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="Destination ZIP path")
    output = parser.parse_args().output
    digest = build(output)
    print(f"{digest}  {output}")


if __name__ == "__main__":
    main()
