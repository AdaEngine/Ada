#!/usr/bin/env python3
"""Build the reference DLLs in an x64 Visual Studio developer shell."""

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
    ("configured-tools", "Configured Tools", "ConfiguredTools", "int", "points", "Add the configured bonus."),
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
        if slug == "configured-tools":
            manifest["abiVersion"] = 2
            manifest["integerSettings"] = [
                {"id": "bonus", "label": {"en": "Bonus points"}, "minimum": 1, "maximum": 100},
                {"id": "limit", "label": {"en": "Initial limit"}, "minimum": 1, "maximum": 100},
            ]
            manifest["windowsX64"]["localDependencies"] = [{
                "path": "bin/windows-x64/score-support.dll", "label": {"en": "Score support DLL"},
                "sourcePath": "bin/score-support.dll",
            }]
            output.mkdir(parents=True, exist_ok=True)
            subprocess.run(
                ["cl", "/nologo", "/std:c11", "/LD", "/MT", str(HERE / "ScoreSupport.c"),
                 f"/Fe:{output / 'score-support.dll'}", "/link", "/MACHINE:X64", f"/IMPLIB:{work / 'support.lib'}"],
                cwd=work, check=True,
            )
        api = {
            "revision": 1, "namespace": namespace,
            "methods": [
                {"name": "value", "documentation": help_text, "parameters": [{"name": parameter, "type": kind}], "result": kind}
            ],
        }
        (package / MANIFEST).write_text(json.dumps(manifest), encoding="utf-8")
        (package / "api.json").write_text(json.dumps(api), encoding="utf-8")
        build(package, output / f"{slug}.zip")
        if slug == "configured-tools":
            manifest["version"] = "1.1.0"
            manifest["integerSettings"].pop()
            (package / MANIFEST).write_text(json.dumps(manifest), encoding="utf-8")
            build(package, output / "configured-tools-update.zip")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    options = parser.parse_args()
    for example in EXAMPLES:
        build_example(options.output.resolve(), *example)
