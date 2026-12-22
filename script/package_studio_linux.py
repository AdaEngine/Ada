#!/usr/bin/env python3
"""Package a relocatable Linux Studio with resources, Swift runtime and source SDK."""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile

from ensure_linux_lore import ensure as ensure_lore

ROOT = Path(__file__).resolve().parents[1]


def write_checksum(asset):
    with asset.open("rb") as stream:
        digest = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    asset.with_name(asset.name + ".sha256").write_text(
        digest.hexdigest() + "  " + asset.name + "\n", encoding="utf-8",
    )


def stage_launchers(directory, architecture):
    # The portable launcher must work before the Swift runtime is installed.
    subprocess.run(
        ["go", "build", "-mod=readonly", "-buildvcs=false", "-trimpath", "-o", str(directory.resolve() / "adastudio-install"), "."],
        cwd=ROOT / "Editor/scripts/studio-install", check=True,
        env=os.environ | {"CGO_ENABLED": "0", "GOOS": "linux",
                          "GOARCH": {"x86_64": "amd64", "aarch64": "arm64"}[architecture]},
    )
    (directory / "ada-studio").write_text('''#!/usr/bin/env bash
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ "${1:-}" == --ada-studio-cli && "${2:-}" == install ]]; then
  shift
  if [[ -f "$root/adastudio-install" && -x "$root/adastudio-install" ]]; then
    exec "$root/adastudio-install" "$@"
  fi
  while (( $# > 1 )); do
    if [[ "$1" == --format && "$2" == json ]]; then
      echo '{"ok":false,"command":"install","error":"Cannot run adastudio-install. Use the portable release installer."}'
      exit 4
    fi
    shift
  done
  echo "Cannot run adastudio-install. Use the portable release installer." >&2
  exit 4
fi
export LD_LIBRARY_PATH="$root/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export ADA_STUDIO_SDK="$root/BuildSDK"
export ADAENGINE_PACKAGE_PATH="$root/BuildSDK/AdaEngine"
export ADAENGINE_GRAVITY_PACKAGE_PATH="$root/BuildSDK/AdaScript"
if [[ -z "${ADAENGINE_SAGA_PACKAGE_PATH:-}" && -f "$root/BuildSDK/SAGA/Package.swift" ]]; then
  export ADAENGINE_SAGA_PACKAGE_PATH="$root/BuildSDK/SAGA"
fi
export ADAENGINE_SKIP_SWIFTLINT=1
exec "$root/AdaEditor" "$@"
''', encoding="utf-8")
    (directory / "ada-studio").chmod(0o755)
    (directory / "adastudio").write_text('''#!/usr/bin/env bash
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec "$root/ada-studio" --ada-studio-cli "$@"
''', encoding="utf-8")
    (directory / "adastudio").chmod(0o755)


def package(binary_directory, compiler, output, version):
    if not version or any(c not in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_" for c in version):
        raise ValueError("Version must be a filename component")
    metadata = json.loads(subprocess.check_output(["swift", "-print-target-info"], text=True))
    triple = metadata["target"]["triple"]
    if "linux" not in triple:
        raise RuntimeError("Run this packager with a Linux Swift toolchain")
    output.mkdir(parents=True, exist_ok=True)
    name = "AdaStudio-" + version + "-" + triple.split("-")[0] + "-linux"
    destination = output / name
    archive = output / (name + ".tar.gz")
    if destination.exists() or archive.exists():
        raise FileExistsError("Distribution already exists: " + str(destination))
    with tempfile.TemporaryDirectory(prefix=".ada-linux-", dir=output) as work:
        directory = Path(work) / name
        directory.mkdir()
        for executable in ("AdaEditor", "gravity-lsp", "AdaPackageTool"):
            shutil.copy2(binary_directory / executable, directory / executable)
        for resource in binary_directory.glob("*.resources"):
            shutil.copytree(resource, directory / resource.name)
        for required in ("AdaEditor_AdaEditor.resources/Assets", "AdaEngine_AdaRender.resources"):
            if not (directory / required).is_dir():
                raise RuntimeError("Missing SwiftPM resources: " + required)
        runtime = directory / "lib"
        runtime.mkdir()
        lore_sdk = ensure_lore()
        shutil.copy2(lore_sdk / "liblore.so", runtime / "liblore.so")
        lore_notices = directory / "ThirdPartyNotices/Lore"
        lore_notices.mkdir(parents=True, exist_ok=True)
        for notice in ("LICENSE.txt", "THIRD-PARTY-NOTICES.txt"):
            shutil.copy2(lore_sdk / notice, lore_notices / notice)
        for path in metadata["paths"]["runtimeLibraryPaths"]:
            for library in Path(path).glob("*.so*"):
                if not (runtime / library.name).exists():
                    shutil.copy2(library, runtime / library.name)
        spec = importlib.util.spec_from_file_location("stage_build_sdk", ROOT / "Editor/scripts/stage-build-sdk.py")
        sdk = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(sdk)
        sdk.stage(ROOT, compiler, directory / "BuildSDK")
        stage_launchers(directory, triple.split("-")[0])
        (directory / "release.json").write_text(json.dumps({
            "version": version,
            "distribution": "standalone",
            "platform": "linux",
            "architecture": triple.split("-")[0],
        }, indent=2) + "\n", encoding="utf-8")
        shutil.copy2(ROOT / "LICENSE", directory / "LICENSE-AdaEngine")
        # Swiftly's `swift` is a launcher, so derive the actual toolchain from compiler metadata.
        toolchain = Path(metadata["paths"]["runtimeResourcePath"]).parent.parent
        swift_license = toolchain / "share/swift/LICENSE.txt"
        shutil.copy2(swift_license, directory / "LICENSE-Swift.txt")
        (directory / "README.txt").write_text(
            "Ada Studio Standalone for Linux\n\nRun ./ada-studio from this folder.\n"
            "Requires a Wayland or X11 desktop, Vulkan drivers, the Mado system libraries, libpulse and Zenity.\n"
            "Built on the current host: use a distribution with compatible glibc/libstdc++.\n"
            "Swift runtime, resources, AdaScript compiler and source BuildSDK are bundled.\n"
            "Building Swift games requires Swift 6.3.2, clang and pkg-config. "
            "See the Linux development guide for the development library packages.\n"
            "Web/Android export, remote AdaPlayer, local agents and debugger parity are not validated on Linux.\n",
            encoding="utf-8",
        )
        # Resolve every executable with the bundled runtime, detecting missing host dependencies.
        environment = os.environ | {"LD_LIBRARY_PATH": str(runtime)}
        for executable in (directory / "AdaEditor", directory / "gravity-lsp", directory / "AdaPackageTool",
                           directory / "BuildSDK/AdaScript/gravity", runtime / "liblore.so"):
            result = subprocess.run(["ldd", str(executable)], env=environment, text=True, capture_output=True)
            if "not found" in result.stdout or result.returncode not in (0, 1):
                raise RuntimeError("Unresolved Linux dependencies: " + result.stdout + result.stderr)
        subprocess.run([str(directory / "BuildSDK/AdaScript/gravity"), "--help"], env=environment, check=True, stdout=subprocess.DEVNULL)
        shutil.move(str(directory), destination)
    with tarfile.open(archive, "w:gz") as bundle:
        bundle.add(destination, arcname=name)
    write_checksum(archive)
    portable = output / ("adastudio-linux-" + triple.split("-")[0])
    shutil.copy2(destination / "adastudio-install", portable)
    write_checksum(portable)
    return destination


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ("binary-directory", "compiler", "output"):
        parser.add_argument("--" + option, type=Path, required=True)
    parser.add_argument("--version", required=True)
    args = parser.parse_args()
    print(package(args.binary_directory.resolve(), args.compiler.resolve(), args.output.resolve(), args.version))


if __name__ == "__main__":
    main()
