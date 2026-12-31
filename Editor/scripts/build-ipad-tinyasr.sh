#!/bin/bash
# Run from any directory on the Mac that builds Ada Studio. Example
# bash Editor/scripts/build-ipad-tinyasr.sh -destination 'generic/platform=iOS' archive
set -euo pipefail
cd "$(dirname "$0")/.."
revision=29ff35e2c8fe4fa8d051bdce0eaf414e112a2342
work=".build-tools/ipad-tinyasr/$revision"
source_dir="$work/TinyASR-Plugin"
mkdir -p "$work"
if [[ ! -d "$source_dir/.git" ]]; then
    git clone --no-checkout https://github.com/AdaEngine/TinyASR-Plugin.git "$source_dir"
    git -C "$source_dir" checkout --detach "$revision"
fi
if [[ "$(git -C "$source_dir" rev-parse HEAD)" != "$revision" || -n "$(git -C "$source_dir" status --porcelain --untracked-files=all)" ]]; then
    echo "Expected the clean, pinned TinyASR-Plugin checkout." >&2
    exit 1
fi
# Never share a SwiftPM dependency graph or DerivedData with Ada Mirror.
build="$(mktemp -d "$work/build.XXXXXXXX")"
python3 -B "$source_dir/package_ipad.py" framework --output "$build" --cache "$work/cache"
export ADA_STUDIO_TINYASR_XCFRAMEWORK="$build/CTinyASR.xcframework"
if [[ "${1:-}" == "--prepare" ]]; then
    printf '%s\n' "$ADA_STUDIO_TINYASR_XCFRAMEWORK"
    exit 0
fi
xcodegen generate
xcodebuild -project AdaEditor.xcodeproj -scheme AdaEditor-iPadOS \
    -derivedDataPath "$PWD/$build/DerivedData" \
    ADA_STUDIO_TINYASR_XCFRAMEWORK="$ADA_STUDIO_TINYASR_XCFRAMEWORK" \
    LD_GENERATE_MAP_FILE=YES STRIP_INSTALLED_PRODUCT=NO "$@"
