"""Stage the pinned Khronos headers, native loader and distribution license."""
import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import zipfile

CACHE = Path(__file__).resolve().parents[2] / ".build-tools/sdk"
RELEASE = "https://github.com/KhronosGroup/OpenXR-SDK-Source/releases/download/release-1.1.65/"
PACKAGES = {
    "android": (
        "openxr_loader_for_android-1.1.65.aar",
        "a298c326085b09181c85235fb04d37510939bd30938ed4322c093c09780e8643",
        "prefab/modules/headers/include/", "jni/arm64-v8a/libopenxr_loader.so", "META-INF/LICENSE",
    ),
    "windows": (
        "openxr_loader_windows-1.1.65.zip",
        "859d7de35b7a968112db770b09ed8bddeed3cb16fd8ae070643a857676bea6fd",
        "include/", "x64/bin/openxr_loader.dll", "share/doc/openxr/LICENSE",
    ),
}


def prepare(cache, platform, destination=None):
    name, checksum, headers, loader, license_path = PACKAGES[platform]
    archive = cache / name
    if not archive.exists():
        raise FileNotFoundError(f"Run python Tools/OpenXR/sdk.py {platform} --download first")
    if hashlib.sha256(archive.read_bytes()).hexdigest() != checksum:
        raise ValueError(f"OpenXR archive checksum mismatch: {archive}")
    output = (destination or cache) / platform
    (output / "include/openxr").mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(archive) as sdk:
        for header in ("openxr.h", "openxr_platform.h", "openxr_platform_defines.h"):
            relative = "openxr/" + header
            (output / "include" / relative).write_bytes(sdk.read(headers + relative))
        (output / Path(loader).name).write_bytes(sdk.read(loader))
        (output / "OpenXR-LICENSE.txt").write_bytes(sdk.read(license_path))
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=PACKAGES)
    parser.add_argument("--download", action="store_true")
    parser.add_argument("--stage", type=Path, help="Windows executable directory")
    args = parser.parse_args()
    if args.stage and args.platform != "windows":
        parser.error("Use Tools/Android/android.py --openxr to stage the Android loader")
    if args.download:
        name = PACKAGES[args.platform][0]
        CACHE.mkdir(parents=True, exist_ok=True)
        subprocess.run(["curl", "--proto", "=https", "-fL", RELEASE + name, "-o", str(CACHE / name)], check=True)
    output = prepare(CACHE, args.platform)
    if args.stage:
        for file in ("openxr_loader.dll", "OpenXR-LICENSE.txt"):
            shutil.copy2(output / file, args.stage / file)
    print(output)


if __name__ == "__main__":
    main()
