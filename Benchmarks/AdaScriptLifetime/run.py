"""Freeze and measure old AdaScript, then replay A/B/C in a counterbalanced order."""

from __future__ import annotations

import argparse
import csv
import datetime as dt
import itertools
import json
import math
import os
import statistics
import subprocess
import time
from contextlib import contextmanager
from pathlib import Path

import build
from results import Comparison, Sample, Series

MICRO = {
    "scalar": (5000050000, 100000),
    "fresh": (5000050000, 100000),
    "reuse": (5000050000, 100000),
    "helper": (5000050000, 100000),
    "objects": (5000050000, 100000),
    "direct": (100010000, 10000),
    "captured": (100010000, 10000),
    "skipped": (10000, 10000),
}
GAMES = (*build.GAMES, "swaps")
ORDERS = tuple(itertools.permutations("ABC"))
BACKENDS = ("vm", "aot")


def utc():
    return dt.datetime.now(dt.UTC).isoformat()


def micro_cases(backend, variant):
    return [case for case in MICRO if backend == "vm" or variant == "C" or case not in ("captured", "skipped")]


def game_oracle(case, count):
    """Derive each expected sum without calling the script or consuming its output."""
    actors = 512 if case in ("chunks", "read") else 120
    gain = 2 if case in ("combined", "stress") else 1
    bonus = int(case in ("frame", "chunks", "combined", "stress", "reuse"))
    age = total = installs = 0
    for frame in range(1, count + 1):
        if (case == "stress" and frame % 100 == 0) or (case == "swaps" and frame > 120 and (frame - 120) % 10 == 0):
            age = 0
            installs += 1
        age += 1
        ticks = (0, 1, 2, 8)[(frame - 1) % 4]
        cache = age if case in ("scene", "combined", "swaps", "stress") else 0
        total += gain * (actors * (actors + 1) // 2 + actors * (ticks + bonus + cache))
        yield total, actors, ticks, installs


def pct(values, p):
    if not values:
        return None
    return sorted(values)[math.ceil(len(values) * p / 100) - 1]


def numeric(value):
    v = float(value)
    if not math.isfinite(v) or v < 0:
        raise ValueError(f"Bad measurement {value}")
    return v


def validate(rows, backend, name, warmup, n, *, game=False, corrupt=False):
    if len(rows) != n + warmup:
        raise ValueError(f"{backend} {name}: expected {n + warmup} rows, got {len(rows)}")
    if game:
        trace = list(game_oracle(name, len(rows)))
        expected = [(s, k) for s, k, _, _ in trace]
        for j, (row, (_, actors, ticks, installed)) in enumerate(zip(rows, trace, strict=True)):
            if (int(row["ticks"]), int(row["installs"])) != (ticks, installed):
                raise ValueError(f"{name}: tick/install mismatch at {j}")
            if int(row["tick_sum"]) < (j + 2) * actors:
                raise ValueError(f"{name}: missing change tick at {j}")
            numeric(row["replace_ms"])
    else:
        expected = [MICRO[name]] * len(rows)
    if corrupt:
        expected[-1] = (expected[-1][0] + 1, expected[-1][1])
    samples = []
    for row in rows:
        count = int(row["collections"])
        pauses = [numeric(t) for t in row["pauses"].split("|") if t]
        if len(pauses) != count or (backend == "aot" and count):
            raise ValueError(f"{name}: invalid GC observations")
        if abs(sum(pauses) - numeric(row["gc_ms"])) > 1e-5:
            raise ValueError(f"{name}: inconsistent GC total")
        samples.append(Sample(row["backend"], row["case"], int(row["index"]) + warmup, int(row["result"]),
                              int(row["work"]), numeric(row["ms"]), count, numeric(row["gc_ms"]),
                              numeric(row["reset_ms"]) if "reset_ms" in row else None))
    Series(backend, name, tuple(expected), tuple(samples))
    return rows[warmup:]


def execute(out, archive, variant, backend, name, label, warmup, n, *, game=False, diagnostic=False, capacity=False):
    folder = out / "raw" / variant / backend
    folder.mkdir(exist_ok=True, parents=True)
    prefix = folder / label
    root = archive / ("A0" if variant == "A" else variant)
    env = dict(os.environ)
    env["PATH"] = os.pathsep.join([str(archive / "runtime"), str(build.CACHE), env["PATH"]])
    if game:
        script = {"swaps": "scene", "stress": "combined"}.get(name, name)
        cmd = [root / "game.exe", backend, name, warmup, n, root / backend / (script + ".ada")]
    else:
        cmd = [root / backend / ("host-diagnostic.exe" if diagnostic else "host.exe"),
               root / backend / "micro.gravity", name, warmup, n, int(capacity)]
    cmd = [str(x) for x in cmd]
    started = time.monotonic()
    with prefix.with_suffix(".csv").open("xb") as data, prefix.with_suffix(".log").open("xb") as log:
        proc = subprocess.run(cmd, stdout=data, stderr=log, env=env, cwd=out, check=False, timeout=600)
    with (out / "executions.jsonl").open("a", encoding="utf-8") as stream:
        stream.write(json.dumps({"argv": cmd, "file": str(prefix.relative_to(out)), "end": utc(),
                                 "seconds": time.monotonic() - started, "status": proc.returncode}) + "\n")
    lines = prefix.with_suffix(".log").read_text(encoding="utf-8").splitlines()
    if proc.returncode or any(x.startswith(("error,", "Gravity ")) for x in lines):
        raise RuntimeError(f"{prefix} exited {proc.returncode}: {lines[-4:]}")
    if backend == "aot" and not any(x.startswith("abi,") for x in lines):
        raise ValueError("Missing compiled module marker")
    if name == "swaps" and not any(x == "requests,superseded,failed" for x in lines):
        raise ValueError("Missing failed and superseded requests")
    with prefix.with_suffix(".csv").open(encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream))
    limit = next((x for x in lines if x.startswith("limit,")), "")
    if limit:
        if not (capacity or name == "stress") or warmup or int(limit.split(",")[1]) != len(rows) + 1 or not rows:
            raise ValueError(f"Invalid capacity result {limit}")
        n = len(rows)
    validated = validate(rows, backend, name, warmup, n, game=game)
    return validated, lines


def summarize(rows, lines, backend, *, diagnostic=False):
    times = [float(row["ms"]) for row in rows]
    result = {"n": len(rows), "ms": statistics.median(times), "p95": pct(times, 95),
              "p99": pct(times, 99), "worst": max(times), "last": int(rows[-1]["result"])}
    if "replace_ms" in rows[0]:
        swaps = [float(r["replace_ms"]) for r in rows if float(r["replace_ms"]) > 0]
        if swaps:
            result.update(replacements=len(swaps), replacement_ms=statistics.median(swaps),
                          replacement_p95=pct(swaps, 95))
    if backend == "vm":
        pauses = [float(t) for row in rows for t in row["pauses"].split("|") if t]
        result.update(gc=len(pauses), gc_ms=sum(pauses), pause_max=max(pauses, default=None),
                      pause_median=statistics.median(pauses) if pauses else None,
                      pause_p95=pct(pauses, 95), pause_p99=pct(pauses, 99))
    if "requests" in rows[0]:
        if diagnostic or backend == "aot":
            for key in ("requests", "requested"):
                result[key] = statistics.median(int(row[key]) for row in rows)
        if diagnostic:
            result["managed"] = statistics.median(int(row["managed"]) for row in rows)
        if backend == "aot":
            result["native_used"] = max(int(row["live"]) for row in rows)
        if any(int(r["high"]) for r in rows):
            for key in ("used", "high", "reserved"):
                result[key] = max(int(row[key]) for row in rows)
            result["reset_ms"] = statistics.median(float(row["reset_ms"]) for row in rows)
            if result["used"] != 0:
                raise ValueError("Live region storage after reset")
    for line in lines:
        if line.startswith("memory,"):
            _, key, working, peak, commit, high = line.split(",")
            result[key + "_working"] = int(working)
            result[key + "_commit"] = int(commit)
            if key == "after":
                result.update(peak_working=int(peak), peak_commit=int(high))
        elif line.startswith("region,"):
            _, phase, field, value = line.split(",")
            result["region_" + phase + "_" + field] = int(value)
            if (phase == "after" and field in ("live", "reserved", "roots") or field == "frameLive") and int(value):
                raise ValueError(f"Unreleased {field} at {phase}")
        elif line.startswith("limit,"):
            result["first_limit"] = int(line.split(",")[1])
        elif line.startswith("native_storage,"):
            _, size, calls = line.split(",")
            result.update(native_used=int(size), requests=int(calls))
        elif line.startswith("startup_ms,"):
            result["startup_ms"] = numeric(line.split(",")[1])
    if not {"before_working", "peak_working", "after_working", "active_working"} <= result.keys():
        raise ValueError("Missing process observations")
    if diagnostic and not {"managed", "requests", "requested"} <= result.keys():
        raise ValueError("Missing VM allocation counts")
    if backend == "aot" and any(result.get(key, -1) < 0 for key in ("native_used", "requests")):
        raise ValueError("Missing native allocation counts")
    return result


def check_negative(out):
    rows, _ = execute(out, out, "A0", "vm", "fresh", "negative", 0, 1)
    try:
        validate(rows, "vm", "fresh", 0, 1, corrupt=True)
    except ValueError as exc:
        if "result" not in str(exc):
            raise
        build.write_json(out / "negative.json", {"utc": utc(), "outcome": "rejected", "message": str(exc)})
        return
    raise RuntimeError("The incorrect oracle passed")


def measure(out, old=None):
    """All subprocesses join before the next case starts."""
    results = {}
    if old is None:
        check_negative(out)
    for block, order in enumerate(ORDERS if old else [("A0",)] * 6, 1):
        for variant in order:
            archive = old if variant == "A" else out
            print(f"{utc()} block {block}, {variant}", flush=True)
            for backend in BACKENDS:
                key = results.setdefault(variant, {}).setdefault(backend, {})

                def record(name, case, warm, n, *, archive=archive, variant=variant,
                           backend=backend, block=block, key=key, **args):
                    rows, log = execute(out, archive, variant, backend, case, f"{name}-{block}", warm, n, **args)
                    data = summarize(rows, log, backend, diagnostic=args.get("diagnostic", False))
                    scoped = name in ("game-frame", "game-chunks", "game-scene", "game-swaps", "game-combined", "stress")
                    if variant == "C" and scoped and (data.get("region_active_peak", 0) <= 0 or data.get("region_after_live") != 0):
                        raise ValueError(f"Missing region observations in {name}")
                    if variant == "C" and name in ("micro-fresh", "micro-objects") and data.get("high", 0) <= 0:
                        raise ValueError(f"Missing regional allocation in {name}")
                    key.setdefault(name, []).append(data)
                    if case == "swaps" and data.get("replacements") != 100:
                        raise ValueError(f"{case}: replacement count")
                    return data

                if block <= 3:
                    for case in micro_cases(backend, variant):
                        record("micro-" + case, case, 5, 51)
                        if backend == "vm":
                            record("account-" + case, case, 1, 3, diagnostic=True)
                for case in GAMES:
                    record("game-" + case, case, 120, 1000, game=True)
                if block == 6:
                    record("capacity", "fresh", 0, 20, capacity=True)
                    record("stress", "stress", 0, 10000, game=True)
                build.write_json(out / "summary.json", results)
    return results


def comparable(results, variant, backend, name):
    return results.get(variant, {}).get(backend, {}).get(name)


def report(out, results, old_data):
    lines = ["# AdaScript lifetime measurements", "", (f"Generated {utc()}. Durations are in milliseconds. "
             "Each row summarizes per-process medians. Frame timings exclude setup and verification. "
             "Installation is measured separately."), "",
             "| Run | Backend | Work | Processes | Samples | Median | Min | Max | p95 | p99 | Worst | GC count | GC ms | Peak working MiB |",
             "| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"]
    for variant, backends in results.items():
        for backend, cases in backends.items():
            for case, rows in sorted(cases.items()):
                if case.startswith("account-"):
                    continue
                times = [r["ms"] for r in rows]

                def mid(key, rows=rows):
                    return statistics.median(r[key] for r in rows)

                gc = f"{mid('gc'):g} | {mid('gc_ms'):.5f}" if backend == "vm" else "n/a | n/a"
                lines.append(f"| {variant} | {backend} | {case} | {len(rows)} | {mid('n'):g} | {mid('ms'):.6f} | "
                             f"{min(times):.6f} | {max(times):.6f} | {mid('p95'):.6f} | {mid('p99'):.6f} | "
                             f"{max(r['worst'] for r in rows):.6f} | {gc} | {max(r['peak_working'] for r in rows) / 2**20:.1f} |")
    lines.extend(["", ("GC totals are per run. Native execution has no GC. Process memory includes Swift, libraries and host setup. "
                  "See summary.json for phase-specific process memory, startup, native usage, pause distribution and reset measurements. "
                  "VM allocation requests are from diagnostic builds only. They include C buffer requests and differ from managed objects. "
                  "Raw files include warmups at nonpositive indices. Limits and interrupted runs are capacity results."), ""])
    for variant, backends in results.items():
        for backend, cases in backends.items():
            for key in ("capacity", "stress"):
                row = cases[key][0]
                lines.append(f"- {variant} {backend} {key} completed {row['n']} samples. "
                             f"First limit at {row['first_limit']}." if "first_limit" in row else
                             f"- {variant} {backend} {key} completed all {row['n']} samples.")
    if old_data:
        data = {**old_data, **results}
        comparisons = []
        lines += ["", "## Paired differences", "", ("Positive savings indicate a lower cost. The noise band includes original "
                  "spread and replay drift. A direction must agree in all pairs to support a claim. "
                  "The old native combined case calls the calculation directly. Its opted-in variant has no matched closure baseline."),
                  "", "| Backend | Case | Pair | Change ms | Saved % | Noise ms | Result |",
                  "| --- | --- | --- | ---: | ---: | ---: | --- |"]
        for backend in BACKENDS:
            for case in sorted(results["C"][backend]):
                if case in {"capacity", "stress"} or not comparable(data, "A0", backend, case):
                    continue
                for a, b in (("A0", "A"), ("A", "B"), ("B", "C"), ("A", "C")):
                    if b == "C" and backend == "aot" and case in {"game-combined"}:
                        continue
                    grouped = [data[label][backend][case] for label in ("A0", "A", a, b)]
                    if len({(r["n"], r["last"]) for group in grouped for r in group}) != 1:
                        raise ValueError(f"{case}: unmatched workload")
                    metrics = set.intersection(*(set(r) for group in grouped for r in group))
                    for metric in sorted(metrics - {"last", "n"}):
                        if any(r[metric] is None for group in grouped for r in group):
                            continue
                        series = [tuple(r[metric] for r in group) for group in grouped]
                        comp = Comparison(*series)
                        info = {"backend": backend, "case": case, "pair": a + "-" + b, "metric": metric,
                                "old": statistics.median(comp.old), "new": statistics.median(comp.new),
                                "old_range": [min(comp.old), max(comp.old)], "new_range": [min(comp.new), max(comp.new)],
                                "delta": comp.delta, "saved": comp.saved, "noise": comp.noise, "verdict": comp.verdict}
                        comparisons.append(info)
                        if metric == "ms" and not case.startswith("account-"):
                            saved = f"{comp.saved:.2f}" if comp.saved is not None else "n/a"
                            lines.append(f"| {backend} | {case} | {a} to {b} | {comp.delta:+.6f} | {saved} | "
                                         f"{comp.noise:.6f} | {comp.verdict} |")
        build.write_json(out / "comparison.json", comparisons)
    (out / "report.md").write_text("\n".join(lines) + "\n", encoding="utf-8")


def seal(out, started, checkout):
    verify_checkout(out, checkout)
    evidence = {}
    for folder in ("A0", "B", "C", "raw", "harness", "runtime", "Modules", "CGravity", "CGravity-diagnostic"):
        for path in (out / folder).rglob("*"):
            if path.is_file():
                evidence[path.relative_to(out).as_posix()] = build.digest(path)
    for path in out.iterdir():
        if path.is_file() and path.name != "manifest.json":
            evidence[path.name] = build.digest(path)
    build.write_json(out / "manifest.json", {"started": started, "closed": utc(), "hashes": evidence,
                                            "production_unchanged": True, "orders": ORDERS if (out / "C").is_dir() else ["A0"]})


def verify_old(old):
    build.verify_snapshot(old)
    manifest = json.loads((old / "manifest.json").read_bytes())
    for name, sha in manifest["hashes"].items():
        if build.digest(old / name) != sha:
            raise ValueError(f"Sealed evidence changed: {name}")
    if not manifest["production_unchanged"] or not (old / "negative.json").is_file():
        raise ValueError("An unverified run cannot be the original baseline")
    return json.loads((old / "summary.json").read_bytes())


def check_legacy(out, old):
    for name in ("environment.json", "dependencies.json", "runtime.json"):
        before, after = [json.loads((folder / name).read_bytes()) for folder in (old, out)]
        for field in set(before) | set(after):
            if field != "head" and before.get(field) != after.get(field):
                raise ValueError(f"Mismatched build environment for {field}")
    for f in (old / "A0").rglob("*.ada"):
        if build.digest(f) != build.digest(out / "B" / f.relative_to(old / "A0")):
            raise ValueError(f"Changed legacy input {f}")



@contextmanager
def source_checkout(checkout):
    # The SwiftPM cache refers to the checkout which built it. Only source
    # discovery and freezing should use the independent comparison checkout.
    root, source = build.ROOT, build.SOURCE
    if checkout:
        build.ROOT = checkout.resolve(strict=True)
        build.SOURCE = build.ROOT / "Sources"
    try:
        yield
    finally:
        build.ROOT, build.SOURCE = root, source


def verify_checkout(out, checkout):
    with source_checkout(checkout):
        build.verify_snapshot(out, check_worktree=True)


def compile_inputs(out, checkout):
    """Build the frozen engines before any timing. No cases run in this step."""
    out.mkdir(parents=True, exist_ok=False)
    started = utc()
    with source_checkout(checkout):
        build.write_json(out / "environment.json", build.environment())
        build.snapshot(out)
    builder = build.Build(out)
    builder.compiler()
    builder.compiler(diagnostic=True)
    for target in build.MODULES:
        builder.swift(target)
    files = [out / "gravity.exe", *(out / f"{m}.obj" for m in build.MODULES)]
    for folder in ("CGravity", "CGravity-diagnostic", "Modules"):
        files.extend((out / folder).glob("*"))
    hashes = {str(f.relative_to(out)): build.digest(f) for f in files if f.is_file()}
    build.write_json(out / "engine.json", {"started": started, "hashes": hashes, "closed": utc()})


def prepared_build(out, checkout):
    if (out / "manifest.json").exists() or (out / "executions.jsonl").exists():
        raise ValueError("Choose a fresh output directory for each experiment")
    compiled = json.loads((out / "engine.json").read_bytes())
    for name, sha in compiled["hashes"].items():
        if build.digest(out / name) != sha:
            raise ValueError(f"Changed engine artifact {name}")
    inputs = json.loads((out / "inputs.json").read_bytes())
    # Calibration may refine fixtures before freezing the first measurement.
    # Neither the production sources nor the compiler/probe can change.
    for name in ("probe.h", "build.py"):
        if inputs["harness"][name] != build.digest(build.HERE / name):
            raise ValueError(f"Rebuild after changing {name}")
    with source_checkout(checkout):
        if inputs["production"] != build.inputs():
            raise ValueError("Rebuild after changing production inputs")
    for f in build.HERE.iterdir():
        if f.suffix in (".ada", ".c", ".h", ".py", ".swift"):
            target = out / "harness" / f.name
            build.shutil.copyfile(f, target)
            inputs["harness"][f.name] = build.digest(target)
    build.write_json(out / "inputs.json", inputs)
    verify_checkout(out, checkout)
    return build.Build(out)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("phase", choices=("compile", "baseline", "compare"))
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--baseline", type=Path)
    parser.add_argument("--prepared", action="store_true")
    parser.add_argument("--engine-root", type=Path, help="Independent source checkout, separate from the SwiftPM cache")
    args = parser.parse_args()
    if (args.phase == "compare") != bool(args.baseline):
        parser.error("Use --baseline only with compare")
    old = args.baseline.resolve() if args.baseline else None
    old_data = verify_old(old) if old else None
    out = args.out.resolve()
    if not args.prepared:
        compile_inputs(out, args.engine_root)
    if args.phase == "compile":
        return
    started = utc()
    builder = prepared_build(out, args.engine_root)
    builder.frontend()
    for variant in ["B", "C"] if old else ["A0"]:
        builder.fixtures(variant)
        builder.hosts(variant)
        builder.hosts(variant, diagnostic=True)
        builder.game_host(variant)
    build.archive_dependencies(out, ("B", "C") if old else ("A0",))
    if old:
        check_legacy(out, old)
    verify_checkout(out, args.engine_root)
    results = measure(out, old)
    report(out, results, old_data)
    if old:
        verify_old(old)
    seal(out, started, args.engine_root)
    print(f"Sealed manifest {build.digest(out / 'manifest.json')} at {out}", flush=True)


if __name__ == "__main__":
    main()
