#!/usr/bin/env python3
"""Build a Steamworks native extension ZIP in an x64 MSVC developer shell."""

import argparse
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]


def build(output: Path, engine_root: Path = ROOT) -> None:
    with tempfile.TemporaryDirectory(prefix="ada-steamworks-") as directory:
        work = Path(directory)
        package = work / "package"
        windows = package / "bin/windows-x64"
        windows.mkdir(parents=True)
        output = output.resolve()
        include = engine_root / "Sources/CAdaNativeExtension/include"
        subprocess.run(
            ["cl", "/nologo", "/W4", "/WX", "/O2", "/Brepro", "/MT", "/std:c11", "/LD", f"/I{include}",
             str(HERE / "steamworks.c"), f"/Fe:{work / 'ada_steamworks.dll'}", "/link", "/MACHINE:X64"],
            cwd=work, check=True,
        )
        shutil.copyfile(work / "ada_steamworks.dll", windows / "ada_steamworks.dll")
        for name in ("native-extension.json", "api.json", "README.md"):
            shutil.copyfile(HERE / name, package / name)
        shutil.copyfile(engine_root / "LICENSE", package / "LICENSE")
        subprocess.run([sys.executable, str(engine_root / "Tools/NativeExtensions/package_extension.py"),
                        str(package), str(output)], check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--engine-root", type=Path, default=ROOT)
    options = parser.parse_args()
    build(options.output, options.engine_root.resolve())
