#!/usr/bin/env python3
"""Package a native extension for Ada Studio."""

import argparse
import json
import os
import tempfile
from pathlib import Path, PurePosixPath
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

MANIFEST = "native-extension.json"


def build(package: Path, output: Path) -> None:
    package = package.resolve(strict=True)
    manifest = json.loads((package / MANIFEST).read_text(encoding="utf-8"))
    targets = {"windowsX64": ("windows-x64", ".dll"), "linuxX64": ("linux-x64", ".so"),
               "androidArm64": ("android-arm64", ".so")}
    names = [MANIFEST, manifest["api"]]
    for key, (folder, suffix) in targets.items():
        if key not in manifest:
            continue
        target = manifest[key]
        payload = [target["library"], *target["dependencies"]]
        for name in payload:
            if PurePosixPath(name).parent.as_posix() != f"bin/{folder}" or not name.lower().endswith(suffix):
                raise ValueError(f"Invalid {key} path {name}")
        names.extend(payload)
    if len(names) == 2:
        raise ValueError("Expected at least one supported extension target")
    names.extend(name for name in ("README.md", "LICENSE") if (package / name).is_file())
    if len({name.casefold() for name in names}) != len(names):
        raise ValueError("Duplicate extension path")

    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".extension-", dir=output.parent) as scratch:
        staged = Path(scratch) / "extension.zip"
        with ZipFile(staged, "w") as archive:
            for name in sorted(names):
                path = PurePosixPath(name)
                source = package.joinpath(*path.parts)
                if path.is_absolute() or path.as_posix() != name or ".." in path.parts or "\\" in name or ":" in name:
                    raise ValueError(f"Invalid extension path {name}")
                if source.resolve(strict=True) != source or not source.is_file():
                    raise ValueError(f"Expected a regular package file at {name}")
                entry = ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0))
                entry.create_system = 3
                entry.external_attr = 0o100644 << 16
                archive.writestr(entry, source.read_bytes(), compress_type=ZIP_DEFLATED, compresslevel=6)
        os.replace(staged, output)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path, help="Directory holding the manifest, API and binaries")
    parser.add_argument("output", type=Path, help="Destination ZIP")
    args = parser.parse_args()
    build(args.package, args.output)


if __name__ == "__main__":
    main()
