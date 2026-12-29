#!/usr/bin/env python3
"""Build reference ZIPs with Windows and optional Linux and Android libraries."""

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


def build_example(output: Path, slug: str, title: str, namespace: str, kind: str,
                  parameter: str, help_text: str, *, windows: bool, elf_compilers: dict[str, tuple[str, str]]) -> None:
    with tempfile.TemporaryDirectory(prefix="ada-extension-") as directory:
        work = Path(directory)
        package = work / "package"
        manifest = {
            "schemaVersion": 1, "id": f"example.{slug}", "name": title, "version": "1.0.0",
            "abiVersion": 1, "api": "api.json",
        }
        source = HERE / f"{namespace}.c"
        package.mkdir()
        if windows:
            binary = f"bin/windows-x64/{slug}.dll"
            library = package / binary
            library.parent.mkdir(parents=True)
            subprocess.run(
                ["cl", "/nologo", "/std:c11", "/LD", "/MT", f"/I{HEADER}", str(source),
                 f"/Fe:{library}", f"/Fo:{work / 'example.obj'}", "/link", "/MACHINE:X64", f"/IMPLIB:{work / 'example.lib'}"],
                cwd=work, check=True,
            )
            manifest["windowsX64"] = {"library": binary, "dependencies": []}
        if slug != "configured-tools":
            for key, (folder, compiler) in elf_compilers.items():
                binary = f"bin/{folder}/lib{slug}.so"
                library = package / binary
                library.parent.mkdir(parents=True)
                subprocess.run([compiler, "-std=c11", "-shared", "-fPIC", "-I", str(HEADER),
                                str(source), "-o", str(library)], cwd=work, check=True)
                manifest[key] = {"library": binary, "dependencies": []}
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
    parser.add_argument("--no-windows", action="store_true", help="Skip the Windows build and its ABI v2 example")
    parser.add_argument("--linux-cc", help="Compiler for Linux x86_64 with glibc (for example, cc on Linux x64)")
    parser.add_argument("--android-cc", help="Android NDK compiler for aarch64-linux-android29")
    options = parser.parse_args()
    elf_compilers = {}
    if options.linux_cc:
        elf_compilers["linuxX64"] = ("linux-x64", options.linux_cc)
    if options.android_cc:
        elf_compilers["androidArm64"] = ("android-arm64", options.android_cc)
    if options.no_windows and not elf_compilers:
        parser.error("Select --linux-cc or --android-cc with --no-windows")
    for example in EXAMPLES:
        if options.no_windows and example[0] == "configured-tools":
            continue
        build_example(options.output.resolve(), *example, windows=not options.no_windows, elf_compilers=elf_compilers)
