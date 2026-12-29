"""Exercise AdaEngine as a source-control dependency from a fresh SwiftPM package."""

import argparse
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path


def build(working_directory, args):
    package = working_directory / "Package.swift"
    package.write_text(
        f'''// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Starter",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "AdaEngine", url: {json.dumps(args.url)}, branch: {json.dumps(args.branch)})],
    targets: [.executableTarget(
        name: "Starter",
        dependencies: [.product(name: "AdaEngine", package: "AdaEngine")],
        plugins: [.plugin(name: "AdaScriptBuildPlugin", package: "AdaEngine")]
    )]
)
''',
        encoding="utf-8",
    )
    sources = working_directory / "Sources" / "Starter"
    sources.mkdir(parents=True, exist_ok=True)
    (sources / "main.swift").write_text(
        "import AdaEngine\n\nlet plugins = AdaScriptPluginsGenerated()\n",
        encoding="utf-8",
    )
    (sources / "Main.ada").write_text("// Starter gameplay\n", encoding="utf-8")
    environment = os.environ.copy()
    for name in ("GRAVITY", "YAMS", "SAGA", "MADO"):
        environment.pop(f"ADAENGINE_{name}_PACKAGE_PATH", None)
    options = ["--package-path", working_directory]
    if args.skip_update:
        options.append("--skip-update")
    command = [args.swift]
    if args.resolve_only:
        command.extend(["package", *options, "resolve"])
    else:
        command.extend(["build", *options, "--jobs", str(args.jobs)])
    return subprocess.run(command, env=environment, check=False).returncode


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", default="https://github.com/AdaEngine/Ada.git")
    parser.add_argument("--branch", default="main")
    parser.add_argument("--swift", default="swift")
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--resolve-only", action="store_true")
    parser.add_argument("--skip-update", action="store_true", help="Use prepared source-control mirrors")
    parser.add_argument("--directory", type=Path, help="Use a dedicated directory for local mirrors or caches")
    args = parser.parse_args()
    def test_source_control_consumer():
        if args.directory:
            directory = args.directory.resolve()
            directory.mkdir(parents=True, exist_ok=True)
            status = build(directory, args)
        else:
            with tempfile.TemporaryDirectory(prefix="ada-swiftpm-consumer-") as temporary:
                status = build(Path(temporary), args)
        if status != 0:
            raise AssertionError(f"SwiftPM consumer exited with status {status}")

    result = unittest.TextTestRunner().run(unittest.FunctionTestCase(test_source_control_consumer))
    return 0 if result.wasSuccessful() else 1


if __name__ == "__main__":
    raise SystemExit(main())
