#!/usr/bin/env python3
"""Build, package and launch a native Swift AdaEngine Android app."""
from __future__ import annotations
import argparse
import base64
import hashlib
import json
import importlib.util
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
import zipfile
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[2]
_xr_spec = importlib.util.spec_from_file_location("openxr_sdk", ROOT / "Tools/OpenXR/sdk.py")
openxr_sdk = importlib.util.module_from_spec(_xr_spec)
_xr_spec.loader.exec_module(openxr_sdk)
ABIS = {"arm64-v8a": ("aarch64", "aarch64-linux-android"), "x86_64": ("x86_64", "x86_64-linux-android")}
SYSTEM_LIBRARIES = {"libc.so", "libm.so", "libdl.so", "liblog.so", "libandroid.so", "libEGL.so", "libGLESv2.so", "libGLESv3.so", "libz.so", "libvulkan.so", "libaaudio.so", "libOpenSLES.so"}
LEGACY_SHADER_EXTENSIONS = {".glsl", ".vert", ".frag", ".comp", ".geom", ".tesc", ".tese"}
# Match standalone and embedded GLSL the same way as AdaWebExportPlugin.
LEGACY_SHADER_DIRECTIVE = re.compile(r"^\s*#\s*(?:version\b|pragma\s+stage\b)", re.MULTILINE)
ANDROID = "{http://schemas.android.com/apk/res/android}"
ACTIVITY = "android.app.NativeActivity"
ET.register_namespace("android", "http://schemas.android.com/apk/res/android")

class AndroidError(RuntimeError):
    pass

def run(command, *, env=None, capture=False):
    command = [str(part) for part in command]
    if not capture:
        print("+ " + " ".join(command), flush=True)
    result = subprocess.run(command, env=env, text=True, stdout=subprocess.PIPE if capture else None, stderr=subprocess.PIPE if capture else None)
    if result.returncode:
        raise AndroidError(f"Command failed ({result.returncode}): {command[0]}\n{result.stderr or ''}")
    return result.stdout if capture else None

def sdk_path(args):
    value = args.android_sdk or os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
    if value:
        return Path(value).expanduser().resolve()
    candidates = [Path.home()/"Library/Android/sdk", Path.home()/"Android/Sdk"]
    return next((path for path in candidates if path.is_dir()), candidates[0])

def tool(path):
    if not path.is_file():
        raise AndroidError(f"Missing tool: {path}")
    return path

def build_env():
    env = os.environ.copy()
    env["ADAENGINE_ANDROID"] = "1"
    env.pop("ADAENGINE_OPENXR", None)
    env.pop("ADAENGINE_HEADLESS", None)
    # Android renders through SAGA Vulkan. SwiftPM resolves the pinned SAGA revision unless a local checkout is named.
    override = env.get("ADAENGINE_SAGA_PACKAGE_PATH")
    if override:
        checkout = Path(override).expanduser().resolve()
        if not (checkout / "Package.swift").is_file():
            raise AndroidError(f"SAGA checkout not found at {checkout}. Fix or unset ADAENGINE_SAGA_PACKAGE_PATH.")
        env["ADAENGINE_SAGA_PACKAGE_PATH"] = str(checkout)
    if not env.get("JAVA_HOME"):
        candidates = [Path("/Applications/Android Studio.app/Contents/jbr/Contents/Home")]
        jdk = next((path for path in candidates if (path/"bin/java").exists()), None)
        if jdk:
            env["JAVA_HOME"] = str(jdk)
            env["PATH"] = str(jdk/"bin") + os.pathsep + env.get("PATH", "")
    return env

def swift_command(args):
    return [args.swift]

def swift_sdk_root(args):
    roots = [Path(args.swift_sdks).expanduser()] if args.swift_sdks else [
        Path.home()/"Library/org.swift.swiftpm/swift-sdks", Path.home()/".swiftpm/swift-sdks", Path.home()/".config/swiftpm/swift-sdks"
    ]
    for root in roots:
        bundle = root/f"{args.swift_sdk}.artifactbundle"/"swift-android"
        if bundle.is_dir():
            return root, bundle
    raise AndroidError(f"Swift SDK {args.swift_sdk} is not installed. See https://docs.adaengine.org/adaengine/androidapps/ or pass --swift-sdks.")

def ndk_path(args):
    value=args.ndk or os.environ.get("ANDROID_NDK_HOME") or os.environ.get("ANDROID_NDK_ROOT")
    if value:
        return Path(value).expanduser().resolve()
    raise AndroidError("Set ANDROID_NDK_HOME or pass --ndk. Configure the Swift Android SDK with its setup script first.")

def ndk_host(ndk):
    hosts=list((ndk/"toolchains/llvm/prebuilt").glob("*"))
    if len(hosts)!=1:
        raise AndroidError(f"Cannot locate LLVM tools in {ndk}")
    return hosts[0]

def validate_options(args):
    if args.openxr and args.abi != "arm64-v8a":
        raise AndroidError("OpenXR requires --abi arm64-v8a")
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+", args.application_id):
        raise AndroidError("application-id must be a Java-style package name")
    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_-]*", args.product):
        raise AndroidError("product must be a SwiftPM dynamic library product name")
    if args.min_sdk < 29 or args.target_sdk < args.min_sdk:
        raise AndroidError("Native host requires Android API 29+ and target-sdk >= min-sdk")
    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)+", args.activity):
        raise AndroidError("activity must be a fully qualified Java class name")
    if args.activity != ACTIVITY and not args.java_source:
        raise AndroidError("A custom activity requires --java-source")
    for source in args.java_source:
        tool(Path(source))
    for callback in args.callback_url:
        url=urlsplit(callback)
        if not args.java_source or not url.scheme or not url.hostname or url.query or url.fragment:
            raise AndroidError("callback-url requires a Java host and a scheme://host/path URL")

def add_openxr_discovery(manifest):
    ET.SubElement(manifest, "uses-feature", {ANDROID+"name": "android.hardware.vr.headtracking", ANDROID+"version": "1", ANDROID+"required": "true"})
    for permission in ("OPENXR", "OPENXR_SYSTEM"):
        ET.SubElement(manifest, "uses-permission", {ANDROID+"name": "org.khronos.openxr.permission." + permission})
    queries = ET.SubElement(manifest, "queries")
    ET.SubElement(queries, "provider", {ANDROID+"authorities": "org.khronos.openxr.runtime_broker;org.khronos.openxr.system_runtime_broker"})
    for service in ("OpenXRRuntimeService", "OpenXRApiLayerService"):
        ET.SubElement(ET.SubElement(queries, "intent"), "action", {ANDROID+"name": "org.khronos.openxr." + service})

def write_manifest(path, args):
    manifest=ET.Element("manifest", {"package": args.application_id})
    ET.SubElement(manifest,"uses-sdk",{ANDROID+"minSdkVersion":str(args.min_sdk),ANDROID+"targetSdkVersion":str(args.target_sdk)})
    if args.openxr:
        add_openxr_discovery(manifest)
    else:
        ET.SubElement(manifest,"uses-feature",{ANDROID+"glEsVersion":"0x00030001",ANDROID+"required":"true"})
    ET.SubElement(manifest,"uses-permission",{ANDROID+"name":"android.permission.INTERNET"})
    app=ET.SubElement(manifest,"application",{ANDROID+"label":args.label,ANDROID+"hasCode":str(bool(args.java_source)).lower(),ANDROID+"debuggable":str(args.configuration=="debug").lower(),ANDROID+"extractNativeLibs":"true",ANDROID+"theme":"@android:style/Theme.Material.NoActionBar.Fullscreen"})
    if args.java_source:
        # Keystore keys cannot be restored with backed-up encrypted preferences.
        app.set(ANDROID+"allowBackup", "false")
    activity=ET.SubElement(app,"activity",{ANDROID+"name":args.activity,ANDROID+"exported":"true",ANDROID+"configChanges":"orientation|screenSize|screenLayout|keyboardHidden|uiMode|density",ANDROID+"windowSoftInputMode":"adjustNothing"})
    ET.SubElement(activity,"meta-data",{ANDROID+"name":"android.app.lib_name",ANDROID+"value":args.product})
    intent=ET.SubElement(activity,"intent-filter")
    ET.SubElement(intent,"action",{ANDROID+"name":"android.intent.action.MAIN"})
    ET.SubElement(intent,"category",{ANDROID+"name":"android.intent.category.LAUNCHER"})
    if args.openxr:
        activity.set(ANDROID+"launchMode", "singleTask")
        activity.set(ANDROID+"screenOrientation", "landscape")
        activity.set(ANDROID+"resizeableActivity", "false")
        activity.set(ANDROID+"theme", "@android:style/Theme.Black.NoTitleBar.Fullscreen")
        if args.openxr == "quest":
            if not args.no_hand_tracking:
                ET.SubElement(manifest, "uses-permission", {ANDROID+"name": "com.oculus.permission.HAND_TRACKING"})
                ET.SubElement(manifest, "uses-feature", {
                    ANDROID+"name": "oculus.software.handtracking", ANDROID+"required": "false"
                })
            ET.SubElement(intent, "category", {ANDROID+"name": "com.oculus.intent.category.VR"})
            ET.SubElement(app, "meta-data", {ANDROID+"name": "com.oculus.supportedDevices", ANDROID+"value": "quest3|quest3s"})
        else:
            ET.SubElement(app, "meta-data", {ANDROID+"name": "pvr.app.type", ANDROID+"value": "vr"})
            if not args.no_hand_tracking:
                ET.SubElement(app, "meta-data", {ANDROID+"name": "handtracking", ANDROID+"value": "1"})
    if args.callback_url:
        activity.set(ANDROID+"launchMode","singleTask")
        for callback in args.callback_url:
            url=urlsplit(callback)
            link=ET.SubElement(activity,"intent-filter")
            if url.scheme == "https":
                link.set(ANDROID+"autoVerify", "true")
            ET.SubElement(link,"action",{ANDROID+"name":"android.intent.action.VIEW"})
            for category in ("DEFAULT","BROWSABLE"):
                ET.SubElement(link,"category",{ANDROID+"name":"android.intent.category."+category})
            ET.SubElement(link,"data",{ANDROID+"scheme":url.scheme,ANDROID+"host":url.hostname,ANDROID+"path":url.path})
    ET.ElementTree(manifest).write(path,encoding="utf-8",xml_declaration=True)


def compile_java(args, output, sdk, build_tools, env):
    """Compile optional NativeActivity services with the SDK's D8, without Gradle."""
    if not args.java_source:
        return []
    classes=output/"java-classes"
    dex=output/"dex"
    # Both directories are task-owned, under the selected APK output directory.
    for directory in (classes, dex):
        if directory.exists():
            shutil.rmtree(directory)
        directory.mkdir(parents=True)
    javac=Path(env["JAVA_HOME"])/"bin/javac" if env.get("JAVA_HOME") else Path(shutil.which("javac") or "javac")
    android_jar=tool(sdk/"platforms"/f"android-{args.target_sdk}"/"android.jar")
    run([javac,"--release","8","-encoding","UTF-8","-classpath",android_jar,"-d",classes,*args.java_source],env=env)
    bytecode=sorted(classes.rglob("*.class"))
    if not bytecode:
        raise AndroidError("Java activity compilation produced no classes")
    run([tool(build_tools/"d8"),"--min-api",str(args.min_sdk),"--lib",android_jar,"--output",dex,*bytecode],env=env)
    return sorted(dex.glob("classes*.dex"))

def needed_libraries(library, readelf):
    output=run([readelf,"--dynamic",library],capture=True)
    return re.findall(r"Shared library: \[([^\]]+)\]",output)

def collect_libraries(library, candidates, readelf):
    """Resolve every non-system DT_NEEDED dependency; fail on missing runtimes."""
    paths={path.name:path for directory in candidates if directory.is_dir() for path in directory.glob("*.so")}
    paths[library.name]=library
    result={}
    pending=[library]
    while pending:
        current=pending.pop()
        if current.name in result:
            continue
        result[current.name]=current
        for name in needed_libraries(current,readelf):
            if name in SYSTEM_LIBRARIES:
                continue
            if name not in paths:
                raise AndroidError(f"Missing runtime {name}, required by {current.name}")
            pending.append(paths[name])
    return result

def stage_resources(binaries, assets):
    """Copy complete SwiftPM bundles and write the native extraction manifest."""
    destination=assets/"bundles"
    destination.mkdir(parents=True,exist_ok=True)
    for directory in binaries.iterdir():
        if directory.is_dir() and directory.suffix in {".bundle",".resources"}:
            target=destination/directory.name
            if target.exists():
                shutil.rmtree(target)
            shutil.copytree(directory,target)
    files=sorted(path.relative_to(destination).as_posix() for path in destination.rglob("*") if path.is_file() and path!=destination/"manifest.txt")
    if not files:
        raise AndroidError("No SwiftPM resource bundles were built")
    (destination/"manifest.txt").write_bytes(("\n".join(files)+"\n").encode("utf-8"))

def is_legacy_shader(path):
    extension = path.suffix.lower()
    if extension in LEGACY_SHADER_EXTENSIONS:
        return True
    if extension not in {".mat", ".shader"}:
        return False
    try:
        source = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return False
    return LEGACY_SHADER_DIRECTIVE.search(source) is not None


def append_payload(unsigned,staging,dex_files=()):
    assets = sorted(path for path in (staging / "assets").rglob("*") if path.is_file())
    legacy_shader = next((path for path in assets if is_legacy_shader(path)), None)
    if legacy_shader is not None:
        path = legacy_shader.relative_to(staging).as_posix()
        raise AndroidError(f"Android export found legacy GLSL shader '{path}'. Port it to WESL or WGSL and rebuild the APK.")

    with zipfile.ZipFile(unsigned,"a",compression=zipfile.ZIP_STORED) as apk:
        for path in dex_files:
            apk.write(path,path.name)
        # Preserve the exact SwiftPM bundle manifest, including dotfiles and
        # UTF-8 names. aapt2 filters dotfiles and omits the ZIP UTF-8 flag;
        # appending with Python would then corrupt non-ASCII directory entries.
        for path in assets:
            apk.write(path,path.relative_to(staging).as_posix(),compress_type=zipfile.ZIP_DEFLATED)
        for path in sorted((staging/"lib").rglob("*.so")):
            apk.write(path,path.relative_to(staging).as_posix())


def select_swift_sdks(args,bundle):
    # Target-triple IDs select the right architecture/API metadata. Restrict
    # discovery to the selected SDK release when several versions are installed.
    selected_sdks=Path(args.scratch).expanduser().resolve()/"swift-sdks"/args.swift_sdk
    selected_sdks.mkdir(parents=True,exist_ok=True)
    link=selected_sdks/f"{args.swift_sdk}.artifactbundle"
    if link.is_symlink() and link.resolve()!=bundle.parent.resolve():
        link.unlink()
    if not link.exists():
        link.symlink_to(bundle.parent,target_is_directory=True)
    if link.resolve()!=bundle.parent.resolve():
        raise AndroidError(f"Unexpected SDK selection path: {link}")
    return selected_sdks

def stage_extension_libraries(package, destination, abi):
    directory = package / "NativeExtensions"
    inventory = directory / "inventory.json"
    if abi != "arm64-v8a":
        raise AndroidError("Native extension APKs require arm64-v8a")
    if not inventory.is_file() or inventory.is_symlink() or inventory.stat().st_size > 2 * 1024 * 1024:
        raise AndroidError("Invalid native extension inventory")
    try:
        packages = json.loads(inventory.read_bytes())
        libraries = [library for entry in packages for library in entry["binaries"]]
    except (ValueError, KeyError, TypeError) as error:
        raise AndroidError("Invalid native extension inventory") from error
    destination.mkdir(parents=True, exist_ok=True)
    names = {path.name.casefold() for path in destination.iterdir()}
    binary_root = directory / abi
    if binary_root.resolve() != binary_root.absolute():
        raise AndroidError("Unexpected native extension source directory")
    for library in libraries:
        if not isinstance(library, dict):
            raise AndroidError("Invalid native extension inventory")
        name = library.get("name")
        if not isinstance(name, str) or not re.fullmatch(r"lib[A-Za-z0-9._-]{1,66}\.so", name):
            raise AndroidError("Invalid native extension library name")
        if name.casefold() in names:
            raise AndroidError(f"Native extension duplicate library: {name}")
        names.add(name.casefold())
        source = binary_root / name
        if source.is_symlink() or not source.is_file() or source.stat().st_size > 16 * 1024 * 1024:
            raise AndroidError(f"Native extension library is missing or invalid: {name}")
        data = source.read_bytes()
        digest = base64.b64encode(hashlib.sha256(data).digest()).decode("ascii")
        if library.get("sha256") != digest:
            raise AndroidError(f"Native extension library changed after review: {name}")
        (destination / name).write_bytes(data)


def build(args):
    validate_options(args)
    env=build_env()
    if args.openxr:
        try:
            bundled = ROOT / "Tools/OpenXR"
            staged = (bundled / openxr_sdk.PACKAGES["android"][0]).is_file()
            xr = openxr_sdk.prepare(bundled if staged else openxr_sdk.CACHE, "android",
                                   Path(args.scratch).expanduser().resolve() / "openxr" if staged else None)
        except ValueError as error:
            raise AndroidError(str(error)) from error
        env["ADAENGINE_OPENXR"] = "1"
    sdk=sdk_path(args)
    tools=sdk/"build-tools"/args.build_tools
    swift_roots,bundle=swift_sdk_root(args)
    ndk=ndk_path(args)
    host=ndk_host(ndk)
    env["ANDROID_NDK_HOME"]=str(ndk)
    version=run(swift_command(args)+["--version"],env=env,capture=True)
    match=re.search(r"Swift version (\d+\.\d+(?:\.\d+)?)",version)
    sdk_version=args.swift_sdk.removeprefix("swift-").removesuffix("-RELEASE_android")
    def normalized(version):
        parts=[int(part) for part in version.split(".")]
        return tuple((parts+[0,0,0])[:3])
    if not match or normalized(match.group(1))!=normalized(sdk_version):
        raise AndroidError(f"Host Swift and Android SDK must match exactly: host={version.strip()}, sdk={args.swift_sdk}")
    output=Path(args.output).expanduser().resolve()
    output.mkdir(parents=True,exist_ok=True)
    selected_sdks=select_swift_sdks(args,bundle)
    staging=output/"staging"
    if staging.exists():
        shutil.rmtree(staging)
    (staging/"lib").mkdir(parents=True)
    assets=staging/"assets"
    scratch=Path(args.scratch).expanduser().resolve()
    abis=list(ABIS) if args.abi=="all" else [args.abi]
    for abi in abis:
        arch,ndk_triple=ABIS[abi]
        triple=f"{arch}-unknown-linux-android{args.min_sdk}"
        command=swift_command(args)+["build","--package-path",args.package,"--scratch-path",scratch,"--swift-sdks-path",selected_sdks,"--swift-sdk",triple,"--build-system","native","--product",args.product,"--configuration",args.configuration,"--jobs",str(args.jobs),"--no-static-swift-stdlib","-Xcc","-include","-Xcc",ROOT/"Tools/Android/c_compat.h"]
        if args.openxr:
            if staged:
                command += ["-Xcc", "-I" + str(xr / "include")]
            if args.no_hand_tracking:
                command += ["-Xcc", "-DADA_XR_NO_HAND_TRACKING"]
            if args.no_hand_grab:
                command += ["-Xswiftc", "-DADA_XR_NO_HAND_GRAB"]
            if args.no_haptics:
                command += ["-Xcc", "-DADA_XR_NO_HAPTICS"]
        run(command,env=env)
        # --show-bin-path is queried with the same destination and configuration.
        binaries=Path(run(command+["--show-bin-path"],env=env,capture=True).strip())
        library=tool(binaries/f"lib{args.product}.so")
        dependencies=collect_libraries(library,[binaries,bundle/"swift-resources/usr/lib"/f"swift-{arch}"/"android",host/"sysroot/usr/lib"/ndk_triple],tool(host/"bin/llvm-readelf"))
        for name,path in dependencies.items():
            target=staging/"lib"/abi/name
            target.parent.mkdir(parents=True,exist_ok=True)
            shutil.copy2(path,target)
            # Keep full DWARF in the original build/SDK files for debugging;
            # APK copies do not need hundreds of MiB of embedded debug data.
            run([tool(host/"bin/llvm-strip"),"--strip-debug",target],capture=True)
        stage_resources(binaries,assets)
        if args.openxr:
            assets.mkdir(exist_ok=True)
            shutil.copy2(xr / "OpenXR-LICENSE.txt", assets)
            for name, path in collect_libraries(xr / "libopenxr_loader.so", [host/"sysroot/usr/lib"/ndk_triple], tool(host/"bin/llvm-readelf")).items():
                if name not in dependencies:
                    shutil.copy2(path, staging/"lib"/abi/name)
        if args.native_extensions:
            stage_extension_libraries(Path(args.package).resolve(), staging/"lib"/abi, abi)
    manifest=output/"AndroidManifest.xml"
    write_manifest(manifest,args)
    unsigned=output/"unsigned.apk"
    dex_files=compile_java(args,output,sdk,tools,env)
    run([tool(tools/"aapt2"),"link","--manifest",manifest,"-I",tool(sdk/"platforms"/f"android-{args.target_sdk}"/"android.jar"),"--version-code","1","--version-name","0.1", "-o",unsigned],env=env)
    append_payload(unsigned,staging,dex_files)
    aligned=output/"aligned.apk"
    run([tool(tools/"zipalign"),"-P","16","-f","4",unsigned,aligned],env=env)
    key=Path(args.debug_keystore).expanduser().resolve() if args.debug_keystore else output/"debug.keystore"
    key.parent.mkdir(parents=True,exist_ok=True)
    if not key.exists():
        keytool=Path(env["JAVA_HOME"])/"bin/keytool" if env.get("JAVA_HOME") else Path(shutil.which("keytool") or "keytool")
        run([keytool,"-genkeypair","-keystore",key,"-storepass","android","-alias","androiddebugkey","-keypass","android","-dname","CN=AdaEngine Android Debug","-keyalg","RSA","-keysize","2048","-validity","10000"],env=env)
    apk=output/f"{args.product}-{args.configuration}.apk"
    run([tool(tools/"apksigner"),"sign","--ks",key,"--ks-key-alias","androiddebugkey","--ks-pass","pass:android","--key-pass","pass:android","--out",apk,aligned],env=env)
    run([tool(tools/"apksigner"),"verify",apk],env=env)
    run([tool(tools/"zipalign"),"-c","-P","16","4",apk],env=env)
    print(f"APK: {apk}")
    return apk

def adb_command(args):
    command=[str(tool(sdk_path(args)/"platform-tools/adb"))]
    if args.serial:
        return command+["-s",args.serial]
    output=run(command+["devices"],capture=True)
    devices=[line.split()[0] for line in output.splitlines()[1:] if len(line.split())>=2 and line.split()[1]=="device"]
    if len(devices)!=1:
        raise AndroidError(f"Expected one authorized Android device, found {len(devices)}. Use --serial; inspect `android.py devices`.")
    return command+["-s",devices[0]]

def launch(args):
    validate_options(args)
    apk=Path(args.apk).expanduser().resolve() if args.apk else build(args)
    tool(apk)
    adb=adb_command(args)
    run(adb+["shell","am","force-stop",args.application_id])
    run(adb+["install","--no-incremental","-r",apk])
    run(adb+["shell","am","start","-W","-n",f"{args.application_id}/{args.activity}"])
    output=run(adb+["shell","pidof",args.application_id],capture=True).strip()
    if not output:
        raise AndroidError("Activity exited during launch; inspect `adb logcat -s AdaEngine AndroidRuntime DEBUG`.")
    print(f"Running {args.application_id}: PID {output}")

def parser():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command",choices=["doctor","build","run","devices"])
    parser.add_argument("--package", help="Swift package containing the Android entry point")
    for flag in ("no-hand-tracking", "no-hand-grab", "no-haptics"):
        parser.add_argument("--" + flag, action="store_true")
    parser.add_argument("--openxr", choices=["quest", "pico"], help="Package an immersive OpenXR app for this headset family")
    parser.add_argument("--native-extensions", action="store_true", help="Stage the exported arm64 native extension inventory")
    parser.add_argument("--product",default="AndroidDemo",help="Name of the Swift dynamic library product")
    parser.add_argument("--application-id",default="org.adaengine.android.demo")
    parser.add_argument("--label",default="AdaEngine Android")
    parser.add_argument("--activity",default=ACTIVITY)
    parser.add_argument("--java-source",action="append",default=[],help="Java source for optional native activity services; repeat for multiple files")
    parser.add_argument("--callback-url",action="append",default=[],help="Custom-scheme callback handled by a Java activity")
    parser.add_argument("--swift",default=os.environ.get("SWIFT_ANDROID_SWIFT","swift"))
    parser.add_argument("--swift-sdk",default=os.environ.get("SWIFT_ANDROID_SDK","swift-6.4.0-RELEASE_android"))
    parser.add_argument("--swift-sdks",default=os.environ.get("SWIFT_ANDROID_SDKS_PATH"))
    parser.add_argument("--ndk")
    parser.add_argument("--android-sdk")
    parser.add_argument("--build-tools",default=os.environ.get("ANDROID_BUILD_TOOLS_VERSION","36.0.0"))
    parser.add_argument("--min-sdk",type=int,default=29)
    parser.add_argument("--target-sdk",type=int,default=36)
    parser.add_argument("--abi",choices=[*ABIS,"all"],default="arm64-v8a")
    parser.add_argument("--configuration",choices=["debug","release"],default="debug")
    parser.add_argument("--scratch",default=os.environ.get("SWIFT_ANDROID_SCRATCH",str(ROOT/".build-android")))
    parser.add_argument("--output",default=str(ROOT/".build-android/apk"))
    parser.add_argument("--debug-keystore",help="Stable development signing key for rebuild/install updates")
    parser.add_argument("--jobs",type=int,default=6)
    parser.add_argument("--serial")
    parser.add_argument("--apk",help="Install an existing APK without rebuilding")
    return parser

def main():
    cli=parser()
    args=cli.parse_args()
    if args.command in ("build", "run") and not args.apk and not args.package:
        cli.error("--package is required to build; pass the Swift package containing the Android entry point")
    try:
        if args.command=="build":
            build(args)
        elif args.command=="run":
            launch(args)
        elif args.command=="devices":
            run([tool(sdk_path(args)/"platform-tools/adb"),"devices","-l"])
        else:
            validate_options(args)
            env=build_env()
            print("SAGA Vulkan:",env.get("ADAENGINE_SAGA_PACKAGE_PATH","pinned revision resolved by SwiftPM"))
            print(run(swift_command(args)+["--version"],env=env,capture=True).strip())
            print("Swift SDK:",swift_sdk_root(args)[1])
            print("NDK:",ndk_host(ndk_path(args)))
            sdk=sdk_path(args)
            for name in ["aapt2","zipalign","apksigner"]:
                print("Tool:",tool(sdk/"build-tools"/args.build_tools/name))
            print("Android platform:",tool(sdk/"platforms"/f"android-{args.target_sdk}"/"android.jar"))
            run([tool(sdk/"platform-tools/adb"),"devices","-l"])
    except (AndroidError,OSError) as error:
        print(f"error: {error}",file=sys.stderr)
        return 1
    return 0

if __name__=="__main__":
    sys.exit(main())
