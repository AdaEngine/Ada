#!/usr/bin/env python3
"""Build both reference DLLs in an x64 Visual Studio developer shell."""

import argparse
import json
import subprocess
import tempfile
from pathlib import Path

from package_extension import MANIFEST, build

HERE = Path(__file__).resolve().parent
HEADER = HERE.parents[1] / "Sources/CAdaNativeExtension/include"
EXAMPLES = (
    ("score-tools", "Score Tools", "ScoreTools", "int", "points", "Add ten points."),
    ("dialogue-tools", "Dialogue Tools", "DialogueTools", "string", "name", "Greet the supplied name."),
)


def build_example(output: Path, slug: str, title: str, namespace: str, kind: str, parameter: str, help_text: str) -> None:
    with tempfile.TemporaryDirectory(prefix="ada-extension-") as directory:
        work = Path(directory)
        package = work / "package"
        binary = f"bin/windows-x64/{slug}.dll"
        library = package / binary
        library.parent.mkdir(parents=True)
        subprocess.run(
            ["cl", "/nologo", "/std:c11", "/LD", "/MT", f"/I{HEADER}", str(HERE / f"{namespace}.c"),
             f"/Fe:{library}", f"/Fo:{work / 'example.obj'}", "/link", "/MACHINE:X64", f"/IMPLIB:{work / 'example.lib'}"],
            cwd=work, check=True,
        )
        manifest = {
            "schemaVersion": 1, "id": f"example.{slug}", "name": title, "version": "1.0.0",
            "abiVersion": 1, "api": "api.json", "windowsX64": {"library": binary, "dependencies": []},
        }
        api = {
            "revision": 1, "namespace": namespace,
            "methods": [
                {"name": "value", "documentation": help_text, "parameters": [{"name": parameter, "type": kind}], "result": kind}
            ],
        }
        (package / MANIFEST).write_text(json.dumps(manifest), encoding="utf-8")
        (package / "api.json").write_text(json.dumps(api), encoding="utf-8")
        build(package, output / f"{slug}.zip")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    options = parser.parse_args()
    for example in EXAMPLES:
        build_example(options.output.resolve(), *example)
