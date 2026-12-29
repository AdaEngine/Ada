"""Generate Studio's disposable Apple app in a fresh staging directory."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess

TOOLS = Path(__file__).resolve().parent
ENGINE = TOOLS.parents[1]


def child(root, relative):
    file = (root / relative).resolve(strict=True)
    file.relative_to(root.resolve())
    if file == root.resolve():
        raise ValueError("Expected a file or subdirectory")
    return file


def stage_spatial(stage, plugin, entry, roots):
    inputs = [TOOLS / "Compiler/main.swift", *sorted((ENGINE / "Sources/AdaScriptCompilerCore").glob("*.swift")),
              ENGINE / "Sources/AdaScripting/AdaScriptStandardLibrary.swift"]
    compiler = stage / "prepare"
    subprocess.run(["/usr/bin/xcrun", "--sdk", "macosx", "swiftc", "-package-name", "StudioGame",
                    "-j", "6", *inputs, "-o", compiler], check=True)
    subprocess.run([compiler, stage / "GameAssets/Sources", entry, stage / "Game.gravity", *roots], check=True)
    host = stage / "App"
    host.mkdir()
    for name in ("SpatialApp.swift", "SpatialRuntime.c", "SpatialRuntime.h"):
        shutil.copyfile(TOOLS / name, host / name)
    for source in plugin.glob("*.swift"):
        shutil.copyfile(child(plugin, source.name), host / source.name)


def prepare(args):
    stage = Path.cwd()
    sdk = args.sdk
    vision = sdk in ("xros", "xrsimulator")
    platform = "visionOS" if vision else "iOS"
    engine = str(ENGINE)
    gravity = ENGINE / "Sources/gravity-lang"
    packages = {"AdaEngine": {"path": engine}}
    dependencies = [{"package": "AdaEngine", "product": "AdaEngine"}]
    plist = "INFOPLIST_KEY_"
    settings = {
        "PRODUCT_BUNDLE_IDENTIFIER": args.identifier, "GENERATE_INFOPLIST_FILE": "YES",
        plist + "CFBundleDisplayName": args.title, "SWIFT_VERSION": "5.0",
        "TARGETED_DEVICE_FAMILY": "7" if vision else "1,2",
        plist + "UIApplicationSceneManifest_Generation": "YES",
        plist + "UILaunchScreen_Generation": "YES",
    }
    if args.sdk_root:
        settings["SDKROOT"] = args.sdk_root
    sources = [{"path": "App"}, {"path": "GameAssets", "type": "folder", "buildPhase": "resources"}]
    if vision and args.spatial:
        config = json.loads(child(stage / "GameAssets", args.spatial).read_text())
        plugin = child(args.project / "Plugins", config["plugin"])
        stage_spatial(stage, plugin, child(stage / "GameAssets", config["entry"]), config["roots"])
        settings.update({
            "SWIFT_OBJC_BRIDGING_HEADER": "App/SpatialRuntime.h",
            "HEADER_SEARCH_PATHS": '"'+str(gravity / "src")+'"',
            plist + "NSHandsTrackingUsageDescription": config["handTracking"],
            plist + "NSWorldSensingUsageDescription": config["worldSensing"],
        })
        dependencies += [{"package": "AdaEngine", "product": "AdaEngineEmbeddable"},
                         {"package": "AdaEngine", "product": "AdaStudioCore"}]
        sources.append({"path": "Game.gravity", "buildPhase": "resources"})
    else:
        gravity_override = os.environ.get("ADAENGINE_GRAVITY_PACKAGE_PATH")
        gravity_package = "AdaEngine"
        if gravity_override:
            gravity_package = "gravity-lang"
            packages[gravity_package] = {"path": gravity_override}
        dependencies += [{"package": "AdaEngine", "product": "AdaMultiplayer"},
                         {"package": gravity_package, "product": "GravityAOT"}]
    app = {"type": "application", "platform": platform, "sources": sources, "dependencies": dependencies,
           "settings": settings, "scheme": {}}
    targets = {"StudioGame": app}
    if args.tests:
        app["scheme"]["testTargets"] = ["StudioGameTests"]
        targets["StudioGameTests"] = {"type": "bundle.unit-test", "platform": platform,
            "sources": [{"path": str(child(args.project, "Tests")),"excludes": ["**/*.ada", "**/*.py"]}],
            "settings": {"PRODUCT_BUNDLE_IDENTIFIER": args.identifier + ".tests", "GENERATE_INFOPLIST_FILE": "YES"},
            "dependencies": [{"target": "StudioGame"}]}
    spec = {"name": "StudioGame", "options": {"deploymentTarget": {platform: "26.0" if vision else "18.0"}},
            "packages": packages, "targets": targets}
    (stage / "project.json").write_text(json.dumps(spec))
    generator = shutil.which("xcodegen", path="/opt/homebrew/bin:/usr/local/bin:" + os.defpath)
    if not generator:
        raise RuntimeError("Install XcodeGen with brew install xcodegen")
    subprocess.run([generator, "generate", "--spec", "project.json"], check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--sdk", choices=("xros", "xrsimulator", "iphoneos", "iphonesimulator"), required=True)
    parser.add_argument("--project", type=Path, required=True)
    parser.add_argument("--identifier", required=True)
    parser.add_argument("--title", required=True)
    parser.add_argument("--sdk-root")
    parser.add_argument("--spatial")
    parser.add_argument("--tests", action="store_true")
    prepare(parser.parse_args())
