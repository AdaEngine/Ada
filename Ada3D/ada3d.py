"""Offline Ada3D experiments. No ML dependencies for the catalog and benchmark."""

import argparse
import csv
import hashlib
import json
import math
import platform
import re
import sys
import time
from collections import defaultdict
from pathlib import Path
from statistics import median

ROOT = Path(__file__).resolve().parent


def rows(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


FROZEN = {item["artifact"]: item["sha256"] for item in rows(ROOT / "research/artifacts.csv")
          if item["source"].startswith("benchmark/")}


def audit_catalog(items):
    partitions = defaultdict(set)
    identities = defaultdict(set)
    for row in items:
        family, digest = row["family"], row["sha256"]
        partitions[family].add(row["split"])
        if family in FROZEN or digest in FROZEN.values():
            partitions[family].add("benchmark")
        identities[digest].add((family, row["training_permission"], row["license"]))
    eligible, excluded, seen, ids, families = [], {}, set(), set(), set()
    for row in items:
        key, family, digest = row["id"], row["family"], row["sha256"]
        if not key or key in ids:
            raise ValueError("Missing or repeated catalog id")
        ids.add(key)
        if not all((row.get(k) or "").strip() for k in ("source", "author", "license", "evidence", "family")):
            excluded[key] = "incomplete provenance"
        elif not re.fullmatch("[a-f0-9]{64}", digest or ""):
            excluded[key] = "invalid digest"
        elif len(partitions[family]) != 1 or len(identities[digest]) != 1:
            excluded[key] = "split leakage or conflicting metadata"
        elif row["training_permission"] != "yes" or row["split"] != "train":
            excluded[key] = "no training permission or held out"
        elif digest in seen:
            excluded[key] = "duplicate"
        elif family in families:
            excluded[key] = "another object from this family already selected"
        else:
            seen.add(digest)
            families.add(family)
            eligible.append(key)
    return {"eligible_train": eligible, "excluded": excluded}


def cases():
    return {row["id"]: row for row in rows(ROOT / "benchmark/cases.csv")}


def summarize(folder):
    reports = {}
    timings = defaultdict(list)
    errors = defaultdict(dict)
    failures = {}
    ids = cases().keys()
    for path in sorted(folder.glob("*/report.json")):
        report = json.loads(path.read_text(encoding="utf-8"))
        key = report["case"]
        if key not in ids or key in reports:
            raise ValueError(f"Unknown or repeated case in {folder}: {key}")
        reports[key] = report
        group = " / ".join(report[field] for field in ("provider", "device", "start"))
        if report["status"] != "exported":
            failures[key] = report.get("error", report["status"])
            errors[group][key] = failures[key]
            continue
        elapsed = float(report["elapsed_s"])
        if not math.isfinite(elapsed) or elapsed < 0:
            raise ValueError("Invalid elapsed time")
        timings[group].append(elapsed)
    summary = {}
    for group in sorted(timings.keys() | errors.keys()):
        ordered = sorted(timings[group])
        n = len(ordered)
        summary[group] = {
            "attempted": n + len(errors[group]), "failed": errors[group],
            "n": n, "median_s": median(ordered) if n else None,
            "p95_s": ordered[math.ceil(0.95 * n) - 1] if n else None,
        }
    return reports, {
        "available": bool(reports), "attempted": len(reports),
        "exported": len(reports) - len(failures), "failed": failures,
        "missing": sorted(ids - reports.keys()), "timings": summary,
    }


def compare(left, right):
    a, left_summary = summarize(left)
    b, right_summary = summarize(right)
    paired, unpaired = [], {}
    for key, case in cases().items():
        if key not in a or key not in b:
            unpaired[key] = "missing attempt"
        elif a[key]["status"] != "exported" or b[key]["status"] != "exported":
            unpaired[key] = "export failed"
        elif (not re.fullmatch("[a-f0-9]{64}", a[key].get("input_sha256", ""))
              or a[key]["input_sha256"] != b[key].get("input_sha256")
              or (key in FROZEN and a[key]["input_sha256"] != FROZEN[key])):
            unpaired[key] = "reference mismatch"
        elif any(item.get("height_m") != float(case["height_m"])
                 or item.get("max_triangles") != int(case["max_triangles"]) for item in (a[key], b[key])):
            unpaired[key] = "budget mismatch"
        else:
            paired.append(key)
    return {"left": left_summary, "right": right_summary, "paired": paired, "unpaired": unpaired}


def record(folder, report):
    pending = folder / "pending.json"
    pending.write_text(json.dumps(report, indent=2), encoding="utf-8")
    pending.replace(folder / "report.json")


def generate(args):
    from inference import REVISION, WEIGHTS, run

    args.out.mkdir(parents=True, exist_ok=False)
    start = time.perf_counter()
    case = cases()[args.case]
    report = {
        "case": args.case, "provider": "TripoSR", "revision": REVISION, "weights": WEIGHTS,
        "start": "cold", "device": "unknown", "host": platform.platform(),
        "python": platform.python_version(), "seed": 0, "resolution": 128,
        "height_m": float(case["height_m"]), "max_triangles": int(case["max_triangles"]),
        "status": "failed", "import": "unverified", "visual": "unverified",
    }
    record(args.out, {**report, "status": "incomplete"})
    try:
        with args.image.open("rb") as stream:
            data = stream.read(16 * 1024**2 + 1)
        if not data or len(data) > 16 * 1024**2:
            raise ValueError("Provide a nonempty PNG up to 16 MiB")
        report["input_sha256"] = hashlib.sha256(data).hexdigest()
        glb = run(data, args.weights, args.out, report)
        if len(glb) > 32 * 1024**2:
            raise ValueError("GLB exceeds 32 MiB")
        report["output_sha256"] = hashlib.sha256(glb).hexdigest()
        report["bytes"] = len(glb)
        staged = args.out / "pending.glb"
        staged.write_bytes(glb)
        staged.rename(args.out / "model.glb")
        report["status"] = "exported"
    except KeyboardInterrupt:
        report.update(status="cancelled", error="interrupted")
    except (OSError, ImportError, RuntimeError, ValueError, TypeError, LookupError, MemoryError, ArithmeticError) as exc:
        report["error"] = f"{type(exc).__name__}: {exc}"
    report["elapsed_s"] = time.perf_counter() - start
    record(args.out, report)
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    audit = commands.add_parser("audit")
    audit.add_argument("catalog", type=Path)
    comparison = commands.add_parser("compare")
    comparison.add_argument("left", type=Path)
    comparison.add_argument("right", type=Path)
    generator = commands.add_parser("generate")
    generator.add_argument("--case", required=True, choices=cases(), metavar="A001..A100")
    for name in ("image", "weights", "out"):
        generator.add_argument("--" + name, required=True, type=Path)
    args = parser.parse_args()
    try:
        if args.action == "audit":
            result = audit_catalog(rows(args.catalog))
        elif args.action == "compare":
            result = compare(args.left, args.right)
        else:
            result = generate(args)
    except (OSError, ValueError, KeyError, TypeError, csv.Error) as exc:
        parser.error(str(exc))
    print(json.dumps(result, indent=2))
    if args.action == "generate" and result["status"] != "exported":
        sys.exit(1)


if __name__ == "__main__":
    main()
