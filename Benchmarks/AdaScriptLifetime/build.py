"""Build the two Windows hosts outside shared SwiftPM caches and archive their inputs."""

from __future__ import annotations

import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CACHE = ROOT / ".build-tools/ada-tool/windows-x86_64/build/studio/x86_64-unknown-windows-msvc/release"
CRT = ["-Xlinker", "/NODEFAULTLIB:libcmt", "-lucrt", "-lmsvcrt", "-lvcruntime"]
MODULES = {
    "AdaScriptCompilerCore": "AdaScriptCompilerCore",
    "Gravity": "gravity-lang/binding/GravitySwift",
    "GravityAOT": "gravity-lang/binding/GravityAOT",
    "AdaECS": "AdaECS",
    "AdaApp": "AdaApp",
    "AdaAnimation": "AdaAnimation",
    "AdaRender": "AdaRender",
    "AdaCorePipelines": "AdaCorePipelines",
    "AdaInput": "AdaInput",
    "AdaUI": "AdaUI",
    "AdaScene": "AdaScene",
    "AdaScripting": "AdaScripting",
}
GAMES = ("legacy", "reuse", "read", "frame", "chunks", "scene", "combined")
SOURCE = ROOT / "Sources"


def digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def inputs():
    files = [ROOT / "Package.swift", ROOT / "Tools/ada-toolchain.json", SOURCE / "gravity-lang/tools/aot_build.py"]
    for folder in MODULES.values():
        files.extend((SOURCE / folder).rglob("*.swift"))
    files.extend(f for f in (SOURCE / "gravity-lang/src").rglob("*") if f.suffix in (".h", ".c"))
    if (ROOT / "Package.resolved").is_file():
        files.append(ROOT / "Package.resolved")
    return {f.relative_to(ROOT).as_posix(): digest(f) for f in sorted(files)}


def snapshot(out: Path):
    override = os.getenv("ADAENGINE_GRAVITY_PACKAGE_PATH")
    if override and Path(override).is_dir() and Path(override).resolve() != SOURCE / "gravity-lang":
        raise RuntimeError("The benchmark requires the bundled Gravity checkout. Check the dependency override.")
    production = inputs()
    harness = {f.name: digest(f) for f in HERE.iterdir() if f.suffix in (".ada", ".c", ".h", ".py", ".swift")}
    for rel, expected in production.items():
        dest = out / "input" / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / rel, dest)
        if digest(dest) != expected:
            raise RuntimeError(f"Unstable input {rel}")
    (out / "harness").mkdir(exist_ok=True)
    for name in harness:
        shutil.copyfile(HERE / name, out / "harness" / name)
    write_json(out / "inputs.json", {"production": production, "harness": harness})


def verify_snapshot(out: Path, check_worktree=False):
    inventory = json.loads((out / "inputs.json").read_bytes())
    for name, sha in inventory["production"].items():
        if digest(out / "input" / name) != sha:
            raise ValueError(f"Changed frozen input {name}")
    for name, sha in inventory["harness"].items():
        if digest(out / "harness" / name) != sha or digest(HERE / name) != sha:
            raise ValueError(f"Changed benchmark {name}")
    if check_worktree:
        current = inputs()
        changed = [p for p in set(current) | set(inventory["production"]) if current.get(p) != inventory["production"].get(p)]
        if changed:
            raise ValueError(f"Production input drift: {sorted(changed)}")


def run(folder, command, *, log="build", env=None):
    command = [str(x) for x in command]
    with (folder / "commands.jsonl").open("a", encoding="utf-8") as stream:
        stream.write(json.dumps({"utc": time.time(), "args": command, "log": log}) + "\n")
    output = folder / f"{log}.log"
    with output.open("ab") as stream:
        result = subprocess.run(command, cwd=folder, stdout=stream, stderr=subprocess.STDOUT, env=env, check=False)
    if result.returncode:
        raise RuntimeError(f"{command[0]} exited {result.returncode} ({output})\n{output.read_bytes()[-2000:].decode(errors='replace')}")


def environment():
    def read(*command):
        return subprocess.check_output(command, cwd=ROOT, text=True, errors="replace").strip()

    return {
        "os": platform.platform(),
        "cpu": platform.processor(),
        "power": read("powercfg", "/getactivescheme"),
        "swift": read("swiftc", "--version"),
        "clang": read("clang", "--version"),
        "python": sys.version,
        "head": read("git", "-c", "core.fsmonitor=false", "rev-parse", "HEAD"),
        "gravity": "Sources/gravity-lang",
        "machine": platform.machine(),
        "clock": "QueryPerformanceCounter / Swift ContinuousClock",
        "seed": "ascending actor keys 1...N, deterministic tick cycle 0,1,2,8",
        "gc_allocations": 4096,
        "native_limit_bytes": 64 << 20,
    }


class Build:
    def __init__(self, out: Path, cache: Path = CACHE):
        self.out = out.resolve()
        self.cache = cache.resolve()
        self.src = self.out / "input/Sources"
        self.gravity = self.src / "gravity-lang/src"
        self.harness = self.out / "harness"
        self.modules = self.out / "Modules"
        self.modules.mkdir(exist_ok=True)
        self.description = json.loads((self.cache / "description.json").read_bytes())
        self.inc = [f"-I{self.gravity / d}" for d in ("compiler", "runtime", "shared", "utils", "optionals")]
        self.cc = ["clang", "-O2", "-std=gnu99", "-D_CRT_SECURE_NO_WARNINGS", "-fms-runtime-lib=dll", *self.inc]
        self.modulemap = self.modules / "cgravity.modulemap"
        self.modulemap.write_text('module CGravity {\n    umbrella "' + self.gravity.as_posix() + '"\n    export *\n}\n')

    def swift(self, target, sources=None):
        print(f"Compiling {target}", flush=True)
        cmd = self.description["swiftCommands"][f"C.{target}-x86_64-unknown-windows-msvc-release.module"]
        args = iter(cmd["otherArguments"])
        flags = []
        for flag in args:
            if flag in ("-num-threads", "-module-cache-path", "-index-store-path", "-emit-objc-header-path"):
                next(args)
                continue
            if flag in ("-g", "-serialize-diagnostics", "-parseable-output", "-emit-objc-header", "-static"):
                continue
            if flag == "-gdwarf" and flags[-1] == "-Xcc":
                flags.pop()
                continue
            if flag == "-entry-point-function-name":
                flags.pop()
                next(args)
                next(args)
                continue
            if "CGravity.build" in flag:
                flag = f"-fmodule-map-file={self.modulemap}"
            elif flag == str(SOURCE / "gravity-lang/src"):
                flag = str(self.gravity)
            flags.append(flag)
        if sources is None:
            sources = sorted((self.src / MODULES[target]).rglob("*.swift"))
            sources += [Path(f) for f in cmd["sources"] if "DerivedSources" in f]
        source_list = self.out / (target + ".sources")
        source_list.write_text("".join(f'"{f.as_posix()}"\n' for f in sources), encoding="utf-8")
        command = [cmd["executable"], "-module-name", target, "-I", self.modules, "-I", self.cache / "Modules",
                   "-module-cache-path", self.out / "cache", *flags, "-emit-object", "-o", target + ".obj"]
        if target != "AdaScriptTest":
            command.extend(["-emit-module", "-emit-module-path", self.modules / (target + ".swiftmodule")])
        else:
            command.extend(["-I", self.out])
        run(self.out, [*command, "@" + str(source_list)], log=target)

    def compiler(self, diagnostic=False):
        suffix = "-diagnostic" if diagnostic else ""
        directory = self.out / ("CGravity" + suffix)
        directory.mkdir(exist_ok=True)
        objects = []
        for c in sorted(self.gravity.glob("*/*.c")):
            if c.parent.name == "cli":
                continue
            obj = directory / (c.stem + ".obj")
            extra = ["-include", self.harness / "probe.h"] if diagnostic else []
            run(self.out, [*self.cc, *extra, "-c", c, "-o", obj])
            objects.append(obj)
        if not diagnostic:
            run(self.out, [*self.cc, self.gravity / "cli/gravity.c", *objects, "-lShlwapi", *CRT, "-o", "gravity.exe"])

    def frontend(self):
        run(self.out, ["swiftc", "-O", "-swift-version", "6", "-I", self.modules, "-module-cache-path", self.out / "cache",
                       self.harness / "prepare.swift", "AdaScriptCompilerCore.obj", "-o", "prepare.exe"], log="frontend")

    def emit(self, variant, backend, name, source):
        directory = self.out / variant / backend
        directory.mkdir(parents=True, exist_ok=True)
        authored = directory / (name + ".ada")
        authored.write_text(source, encoding="utf-8", newline="\n")
        if backend == "vm" and name != "micro":
            return
        prepared = authored.with_suffix(".gravity")
        run(self.out, [self.out / "prepare.exe", backend, authored, prepared], log="prepare")
        if backend == "aot":
            run(self.out, [sys.executable, self.gravity.parent / "tools/aot_build.py", prepared, "--module", name,
                           "--gravity", self.out / "gravity.exe", "--output", directory / (name + ".c")], log="emit")
            run(self.out, [*self.cc, "-c", directory / (name + ".c"), "-o", directory / (name + ".obj")], log="emit")

    def fixtures(self, variant):
        opted = variant == "C"
        for backend in ("vm", "aot"):
            callback = backend == "vm" or opted
            micro = (self.harness / "workloads.ada").read_text(encoding="utf-8")
            if callback:
                micro += "\n" + (self.harness / "callbacks.ada").read_text(encoding="utf-8")
            self.emit(variant, backend, "micro", markers(micro, opted))
            for name in GAMES:
                game = (self.harness / "gameplay.ada").read_text(encoding="utf-8")
                active, lines = True, []
                combined = "combined-callback" if callback else "combined-direct"
                for line in game.splitlines():
                    if line.startswith("//% "):
                        cases = line.split()[1:]
                        active = "all" in cases or name in cases or (name == "combined" and combined in cases)
                    elif active and not (opted and "/*legacy*/" in line):
                        lines.append(line.replace("/*legacy*/", ""))
                self.emit(variant, backend, name, markers("\n".join(lines) + "\n", opted))

    def hosts(self, variant, diagnostic=False):
        for backend in ("vm",) if diagnostic else ("vm", "aot"):
            directory = self.out / variant / backend
            suffix = "-diagnostic" if diagnostic else ""
            if backend == "vm":
                objects = sorted((self.out / ("CGravity" + suffix)).glob("*.obj"))
                flags = ["-DBENCH_ACCOUNTING"] if diagnostic else []
            else:
                objects = [directory / "micro.obj"]
                flags = ["-DBENCH_NATIVE", f"-I{directory}"]
            run(self.out, [*self.cc, *flags, self.harness / "host.c", *objects, "-lShlwapi", "-lPsapi", *CRT,
                           "-o", directory / ("host" + suffix + ".exe")], log="hosts")

    def game_host(self, variant):
        native = self.out / variant / "aot"
        header = '#include <shared/gravity_aot_runtime.h>\n' + "".join(
            f"const gravity_aot_module *{name}_get_module(void);\n" for name in GAMES
        )
        (self.out / "modules.h").write_text(header)
        (self.out / "module.modulemap").write_text('module LifetimeModules { header "modules.h" export * }\n')
        self.swift("AdaScriptTest", [self.harness / "ecs.swift"])
        inputs = next(info["inputs"] for name, info in self.description["writeCommands"].items()
                      if "AdaScriptTest.product" in name and "Objects.LinkFileList" in name)
        replaced = set(MODULES) | {"AdaScriptTest", "CGravity"}
        originals = [Path(row["name"]) for row in inputs if row["kind"] == "file" and row["name"].endswith(".o")]
        objects = [p for p in originals if not any(f"{name}.build" in p.parts for name in replaced)]
        dependencies = {str(f.relative_to(self.cache)): digest(f) for f in objects}
        dependencies["description.json"] = digest(self.cache / "description.json")
        for exe in ("AdaEngineMacros-tool.exe", "GravitySwiftMacros-tool.exe"):
            dependencies[exe] = digest(self.cache / exe)
        write_json(self.out / "dependencies.json", dependencies)
        objects += [self.out / (name + ".obj") for name in [*MODULES, "AdaScriptTest"]]
        objects += sorted((self.out / "CGravity").glob("*.obj"))
        objects += [native / (name + ".obj") for name in GAMES]
        response = self.out / variant / "link.rsp"
        response.write_text("".join(f'"{p.as_posix()}"\n' for p in objects), encoding="utf-8")
        lines = (self.cache.parent.parent / "release.yaml").read_text(encoding="utf-8").splitlines()
        index = next(i for i, line in enumerate(lines) if 'description: "Linking ' in line and 'AdaScriptTest.exe"' in line)
        argv = iter(json.loads(lines[index + 1].split("args: ", 1)[1]))
        command = []
        for flag in argv:
            if flag == "-o":
                next(argv)
                command += ["-o", self.out / variant / "game.exe"]
            elif flag.startswith("@"):
                command.append("@" + str(response))
            elif flag == "-Xlinker":
                option = next(argv)
                if "/ALTERNATENAME:" not in option and option != "-debug:dwarf":
                    command.extend([flag, option])
            elif flag != "-g":
                command.append(flag)
        run(self.out, command, log="link-game")


def markers(text, opted):
    for key, replacement in (("frame", "@frame "), ("scene", "@scene "), ("borrow", "@borrow "),
                             ("callback", ": @noescape () -> Int")):
        text = text.replace("/*" + key + "*/", replacement if opted else "")
    return text


def archive_dependencies(out, variants, cache=CACHE):
    """Preserve the exact link inputs and the non-system runtime DLLs used for replay."""
    import re
    import zipfile

    hashes = json.loads((out / "dependencies.json").read_bytes())
    with zipfile.ZipFile(out / "link-inputs.zip", "x", compression=zipfile.ZIP_DEFLATED, compresslevel=2) as archive:
        for name, sha in hashes.items():
            path = cache / name
            if digest(path) != sha:
                raise ValueError(f"Dependency changed while building: {name}")
            archive.write(path, name)
        archive.write(cache.parent.parent / "release.yaml", "release.yaml")
        for target in MODULES:
            source = cache / (target + ".build/DerivedSources/resource_bundle_accessor.swift")
            if source.is_file():
                archive.write(source, source.relative_to(cache))
    swift = Path(shutil.which("swiftc")).parents[4] / "Runtimes/6.3.1/usr/bin"
    if not (swift / "swiftCore.dll").is_file():
        raise ValueError(f"Missing pinned Swift runtime: {swift}")
    runtime = out / "runtime"
    runtime.mkdir()
    pending = [f for v in variants for f in (out / v).rglob("*.exe")]
    pending += [out / "prepare.exe", out / "gravity.exe"]
    processed = set()
    while pending:
        binary = pending.pop()
        imports = subprocess.check_output(["llvm-readobj", "--coff-imports", binary], text=True, errors="replace")
        for name in re.findall(r"(?im)^\s*Name: ([\w.-]+\.dll)\s*$", imports):
            if name.lower() in processed:
                continue
            processed.add(name.lower())
            source = next((base / name for base in (swift, cache) if (base / name).is_file()), None)
            if source is not None:
                shutil.copyfile(source, runtime / name)
                pending.append(runtime / name)
            elif not (name.lower().startswith(("api-ms-", "ext-ms-")) or
                      (Path(os.environ["SystemRoot"]) / "System32" / name).is_file()):
                raise ValueError(f"Unarchived dependency {name} of {binary}")
    write_json(out / "runtime.json", {p.name: digest(p) for p in runtime.iterdir()})
