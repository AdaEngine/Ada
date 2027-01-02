"""Freeze the old Gravity compiler, then replay identical inputs in balanced process blocks."""

from __future__ import annotations

import argparse
import csv
import hashlib
import itertools
import json
import math
import os
import random
import re
import shutil
import statistics
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def lifetime_driver():
    """Share the existing engine builder and frame oracle without modifying the search path permanently."""
    sys.path.insert(0, str(HERE.parent / "AdaScriptLifetime"))
    try:
        import build
        from run import validate

        return build, validate
    finally:
        sys.path.pop(0)


engine, validate = lifetime_driver()

DEFAULT = ROOT / ".build-tools/typed-ir098"
WORLD = ROOT / ".build-tools/lifetime097-ABC-3"
MODES = {"A": None, "B": "typed-c", "C": "typed-llvm", "control": None}
INPUTS = ("workload.ada", "host.c", "run.py")
FLAGS = ["-O2", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fms-runtime-lib=dll"]
CASES = ("calls", "frame", "chunks")
EXPECTED = sum((i * 13 + 19) % 512 - (i * 7 + 3) % 211 for i in range(100000))


def require(ok, message):
    if not ok:
        raise ValueError(message)


def invoke(folder, cmd, label, env=None):
    before = time.perf_counter()
    engine.run(folder, cmd, log=label, env=env)
    return time.perf_counter() - before


def read(path):
    return json.loads(path.read_bytes())


def snapshot(folder, scalars):
    folder.mkdir(parents=True)
    src = ROOT / "Sources/gravity-lang"
    dest = folder / "input/Sources/gravity-lang"
    for path in [src / "tools/aot_build.py", *sorted((src / "src").glob("*/*.[ch]"))]:
        target = dest / path.relative_to(src)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, target)
        require(
            engine.digest(target) == engine.digest(path),
            f"Source changed during copy {path}",
        )
    for name in INPUTS:
        src_name = "scalar_" + name if scalars and name != "run.py" else name
        shutil.copyfile(HERE / src_name, folder / name)
    engine.Build(folder).compiler()
    return dest


def compile_module(folder, source, name, mode, expected):
    archive = folder / f"{name}.a"
    cmd = [
        sys.executable,
        source / "tools/aot_build.py",
        folder / f"{name}.gravity",
        "--module",
        name,
        "--gravity",
        folder / "gravity.exe",
        "--output",
    ]
    flags = ["--cflag=-fms-runtime-lib=dll"]
    if mode:
        invoke(folder, [*cmd, archive, "--backend", mode, *flags], "emit")
        report = read(folder / f"{name}.selection.json")
        selected = {f["name"] for f in report["functions"] if f["selected"]}
        require(selected == expected, str(report))
    else:
        # The old native archive command forces -fPIC, unsupported by Windows Clang.
        # Build its ordinary C export using the same options as the specialized archive.
        invoke(folder, [*cmd, folder / f"{name}.c"], "emit")
        obj = folder / f"{name}.o"
        invoke(folder, ["clang", *FLAGS, "-c", folder / f"{name}.c", "-o", obj], "emit")
        invoke(folder, ["llvm-ar", "rcs", archive, obj], "emit")
    require(archive.is_file(), "Missing module")
    return archive


def world_inputs(world):
    original = world / "C"
    commands = [
        json.loads(line) for line in (world / "commands.jsonl").read_text().splitlines()
    ]
    link = next(
        c["args"]
        for c in commands
        if c["log"] == "link-game" and str(original / "game.exe") in c["args"]
    )
    require(
        Path(link[0]).resolve() == Path(shutil.which("swiftc")).resolve(),
        "Unexpected Swift toolchain",
    )
    rsp = (original / "link.rsp").read_text()
    return original, link, rsp


def build_variant(folder, world, mode, scalars=False, baseline=False):
    source = snapshot(folder, scalars)
    expected = {"damage", "adjusted"}
    if scalars and not baseline:
        expected.update({"advance", "canHit"})
    original, link, rsp = world_inputs(world)
    env = dict(
        os.environ,
        PATH=os.pathsep.join(
            [str(world / "runtime"), str(engine.CACHE), os.environ["PATH"]]
        ),
    )
    sizes = {}
    timings = []
    for name in ("frame", "chunks"):
        prepared = folder / f"{name}.gravity"
        invoke(
            folder,
            [world / "prepare.exe", "aot", folder / "workload.ada", prepared],
            "prepare",
            env,
        )
        for _ in range(3 if name == "frame" else 1):
            start = time.perf_counter()
            archive = compile_module(folder, source, name, mode, expected)
            if name == "frame":
                timings.append(time.perf_counter() - start)
        key = (original / "aot" / f"{name}.obj").as_posix()
        require(rsp.count(key) == 1, "Missing game input")
        rsp = rsp.replace(key, archive.as_posix())
        sections = subprocess.check_output(["llvm-objdump", "-h", archive], text=True)
        sizes[name] = sum(
            int(n, 16) for n in re.findall(r"\s\.text\s+([0-9a-fA-F]+)\s", sections)
        )
        require(sizes[name] > 0, "Empty text")
    invoke(
        folder,
        [
            "clang",
            *FLAGS,
            folder / "host.c",
            folder / "frame.a",
            *engine.CRT,
            "-o",
            folder / "calls.exe",
        ],
        "host",
    )
    (folder / "link.rsp").write_text(rsp, encoding="utf-8")
    changes = {
        str(original / "game.exe"): str(folder / "game.exe"),
        "@" + str(original / "link.rsp"): "@" + str(folder / "link.rsp"),
    }
    require(all(x in link for x in changes), "Unexpected link recipe")
    invoke(folder, [changes.get(arg, arg) for arg in link], "link-game", env)
    engine.write_json(
        folder / "metrics.json", {"seconds": timings, "code_bytes": sizes}
    )
    manifest = {
        f.relative_to(folder).as_posix(): engine.digest(f)
        for f in sorted(folder.rglob("*"))
        if f.is_file() and f.suffix not in {".log", ".obj"}
    }
    engine.write_json(folder / "manifest.json", manifest)


def verify(folder, scalars=False):
    for rel, digest in read(folder / "manifest.json").items():
        require(
            engine.digest(folder / rel) == digest, f"Changed artifact {folder / rel}"
        )
    for name in INPUTS:
        src_name = "scalar_" + name if scalars and name != "run.py" else name
        require(
            engine.digest(folder / name) == engine.digest(HERE / src_name),
            f"Changed workload {name}",
        )


def sample(folder, world, dest, case):
    env = dict(
        os.environ,
        PATH=os.pathsep.join(
            [str(world / "runtime"), str(engine.CACHE), os.environ["PATH"]]
        ),
    )
    cmd = (
        [folder / "calls.exe"]
        if case == "calls"
        else [folder / "game.exe", "aot", case, "120", "1000", folder / "workload.ada"]
    )
    log = dest.with_suffix(".log")
    with dest.open("xb") as data, log.open("xb") as err:
        subprocess.run(
            cmd, stdout=data, stderr=err, cwd=folder, env=env, check=True, timeout=180
        )
    with dest.open(newline="") as fp:
        rows = list(csv.DictReader(fp))
    if case == "calls":
        require(len(rows) == 112, "Incorrect micro sample count")
        for i, row in enumerate(rows, -11):
            require(
                (int(row["index"]), int(row["result"]), int(row["work"]))
                == (i, EXPECTED, 100000),
                "Micro result mismatch",
            )
        valid = rows[12:]
    else:
        valid = validate(rows, "aot", case, 120, 1000, game=True)
        counters = {
            r[2]: int(r[3])
            for r in csv.reader(log.read_text().splitlines())
            if r[:2] == ["region", "after"]
        }
        require(
            counters["frames"] == 1120
            and not any(counters[k] for k in ("live", "reserved", "roots")),
            "Incorrect retirement",
        )
    times = [float(row["ms"]) for row in valid]
    require(all(math.isfinite(x) and x > 0 for x in times), "Invalid timing")
    trace = [[v for k, v in row.items() if not k.endswith("ms")] for row in rows]
    return {
        "median": statistics.median(times),
        "p95": sorted(times)[math.ceil(0.95 * len(times)) - 1],
        "samples": len(times),
        "result": int(rows[-1]["result"]),
        "trace": hashlib.sha256(json.dumps(trace).encode()).hexdigest(),
        "csv": engine.digest(dest),
    }


def measure(out, world, phase, orders):
    raw = out / phase
    raw.mkdir()
    blocks = []
    for index, order in enumerate(orders):
        print(f"{phase} {index + 1} {order}", flush=True)
        for case in CASES:
            series = {
                key: sample(out / key, world, raw / f"{index}-{case}-{key}.csv", case)
                for key in order
            }
            require(
                len({x["trace"] for x in series.values()}) == 1, "Mismatched traces"
            )
            blocks.append(
                {"case": case, "index": index, "order": order, "series": series}
            )
            engine.write_json(raw / "blocks.json", blocks)
    return blocks


def estimate(blocks):
    rng = random.Random(98)
    results = {}
    for case in CASES:
        values = [b["series"] for b in blocks if b["case"] == case]
        require(len(values) == 12, "Incomplete process blocks")
        summary = {
            k: {
                m: statistics.median(v[k][m] for v in values) for m in ("median", "p95")
            }
            for k in "ABC"
        }
        for left, right in ("AB", "AC", "BC"):
            for metric in ("median", "p95"):
                ratios = [
                    100 * (v[right][metric] / v[left][metric] - 1) for v in values
                ]
                delta = [v[right][metric] - v[left][metric] for v in values]
                draws = sorted(
                    statistics.median(rng.choices(ratios, k=len(values)))
                    for _ in range(20000)
                )
                summary[left + right + "_" + metric] = {
                    "percent": statistics.median(ratios),
                    "difference_ms": statistics.median(delta),
                    "interval": [draws[499], draws[19499]],
                }
        results[case] = summary
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("phase", choices=["freeze", "build", "compare"])
    parser.add_argument("--out", type=Path, default=DEFAULT)
    parser.add_argument("--world", type=Path, default=WORLD)
    parser.add_argument("--scalars", action="store_true", help="Compare new scalar bodies against frozen integer LLVM")
    args = parser.parse_args()
    modes = dict(MODES)
    reference = "A"
    if args.scalars:
        modes.update(A="typed-llvm", ordinary=None)
        reference = "ordinary"
    out, world = args.out.resolve(), args.world.resolve()
    if args.phase == "freeze":
        out.mkdir(parents=True)
        engine.write_json(out / "machine.json", engine.environment())
        if args.scalars:
            build_variant(out / reference, world, None, True)
            verify(out / reference, True)
            measure(out, world, "ordinary-baseline", [(reference,)] * 3)
        build_variant(out / "A", world, modes["A"], args.scalars, baseline=True)
        verify(out / "A", args.scalars)
        measure(out, world, "baseline", ["A"] * 12)
        return
    verify(out / "A", args.scalars)
    require(len(read(out / "baseline/blocks.json")) == 36, "Missing baseline")
    if args.phase == "build":
        for key in ("control", "B", "C"):
            print(f"Building {key}", flush=True)
            build_variant(out / key, world, modes[key], args.scalars)
        return
    for key in modes:
        verify(out / key, args.scalars)
        for name in ("frame", "chunks"):
            require(
                engine.digest(out / key / f"{name}.gravity")
                == engine.digest(out / "A" / f"{name}.gravity"),
                "Prepared source changed",
            )
            if key == "control":
                require(
                    engine.digest(out / key / f"{name}.c")
                    == engine.digest(out / reference / f"{name}.c"),
                    "Default generated C changed",
                )
    measure(out, world, "default-check", [tuple(dict.fromkeys(("A", reference, "control")))])
    orders = ["".join(order) for order in itertools.permutations("ABC")] * 2
    random.Random(98).shuffle(orders)
    blocks = measure(out, world, "comparison", orders)
    engine.write_json(
        out / "results.json",
        {
            "measured": estimate(blocks),
            "blocks": blocks,
            "environment": read(out / "machine.json"),
            "build": {k: read(out / k / "metrics.json") for k in modes},
            "build_hashes": {
                k: engine.digest(out / k / "manifest.json") for k in modes
            },
        },
    )


if __name__ == "__main__":
    main()
