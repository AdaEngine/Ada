#!/usr/bin/env python3
"""Exercise the VM and generated C under Clang AddressSanitizer, outside timed benchmarks."""

import argparse
import base64
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from generate_adascript_aot_fixtures import ROOT, frontend


SOURCE = ROOT / "Sources/gravity-lang/src"
FIXTURES = ROOT / "script/tests/fixtures/adascript-lifetime"
WINDOWS = sys.platform == "win32"


def run(work, env, *arguments):
    subprocess.run(arguments, cwd=work, env=env, check=True)


def browser_check(work, browser, compiler, lowered):
    """Run the actual exported module in an isolated headless Chromium profile."""
    wasm = work / "stress.wasm"
    subprocess.run([sys.executable, SOURCE.parent / "tools/aot_build.py", lowered, "--gravity", compiler,
                    "--module", "stress", "--output", wasm, f"--cflag={FIXTURES / 'browser.c'}"], check=True)
    data = base64.b64encode(wasm.read_bytes()).decode("ascii")
    runner = work / "lifetime.html"
    runner.write_text("""<!doctype html><meta charset="utf-8"><body><script>
    const bytes = Uint8Array.from(atob('""" + data + """'), value => value.charCodeAt(0));
    const module = new WebAssembly.Module(bytes);
    const {exports: app} = new WebAssembly.Instance(module);
    const initial = app.memory.buffer.byteLength;
    const value = app.check_lifetimes();
    if (initial !== app.memory.buffer.byteLength) throw Error("Unexpected memory growth");
    document.body.textContent = "observed=" + value;
    </script></body>""", encoding="utf-8")
    result = subprocess.run([browser, "--headless", "--no-first-run", "--disable-background-networking",
                             "--disable-gpu", "--no-default-browser-check", f"--user-data-dir={work / 'profile'}",
                             "--dump-dom", runner.as_uri()], capture_output=True, timeout=90, check=True)
    if b"<body>observed=8080000</body>" not in result.stdout:
        raise RuntimeError(f"Browser rejected lifetime fixture: {result.stdout[-300:]!r} {result.stderr[-300:]!r}")
    print("browser wasm32 frames=10000 replacements=100 sum=8080000 memory_growth=0")


def check(work, args):
    clang = args.clang
    env = os.environ.copy()
    if WINDOWS:
        resource = Path(subprocess.check_output([clang, "--print-resource-dir"], text=True).strip())
        # Clang may encode the target in the directory (Swift toolchain)
        # or in the filename (LLVM). Do not load the adjacent 32-bit DLL.
        paths = {str(dll.parent) for dll in resource.rglob("*asan*.dll")
                 if "x86_64" in dll.relative_to(resource).as_posix().lower()}
        if not paths:
            raise RuntimeError(f"No x86_64 AddressSanitizer runtime in {resource}")
        env["PATH"] = os.pathsep.join([*sorted(paths), env["PATH"]])
    env["ASAN_OPTIONS"] = "halt_on_error=1:detect_stack_use_after_return=1"
    compiler = args.gravity.resolve(strict=True)
    prepare = args.frontend.resolve(strict=True) if args.frontend else frontend(work)
    headers = ("compiler", "runtime", "shared", "optionals", "utils")
    flags = ["-O1", "-g", "-fno-omit-frame-pointer", "-fsanitize=address", "-std=gnu99",
             "-D_CRT_SECURE_NO_WARNINGS", *(f"-I{SOURCE / folder}" for folder in headers), f"-I{work}"]
    for mode in ("vm", "aot"):
        print(f"Checking {mode} with AddressSanitizer", flush=True)
        lowered = work / f"{mode}.gravity"
        run(work, env, prepare, mode, FIXTURES / "Stress.ada", lowered)
        if mode == "aot":
            run(work, env, compiler, "--emit-c", lowered, "--module", "stress", "-o", work / "stress.generated.c")
            sources = ["-DCHECK_NATIVE"]
        else:
            sources = sorted(path for folder in headers for path in (SOURCE / folder).glob("*.c"))
        output = work / (f"{mode}.exe" if WINDOWS else mode)
        libs = ["-lShlwapi"] if WINDOWS else ["-lm"]
        run(work, env, clang, *flags, FIXTURES / "stress.c", *sources, *libs, "-o", output)
        run(work, env, output, lowered)
    if args.browser:
        browser_check(work, args.browser.resolve(strict=True), compiler, work / "aot.gravity")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gravity", type=Path, required=True, help="Local CLI built from Sources/gravity-lang")
    parser.add_argument("--frontend", type=Path, help="Existing prepare.swift executable built from these sources")
    parser.add_argument("--browser", type=Path, help="Chromium-based executable for the WASM check")
    parser.add_argument("--clang", default=shutil.which("clang") or "clang")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="ada-lifetime-") as directory:
        check(Path(directory), args)


if __name__ == "__main__":
    main()
