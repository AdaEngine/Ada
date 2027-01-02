"""Compare Criterion and AdaUI elapsed samples."""

import argparse
import hashlib
import json
import math
import os
import platform
import re
import statistics
import subprocess
from pathlib import Path

CASES = (
    "full-refresh",
    "cursor-blink",
    "typing",
    "editor-scroll",
    "project-panel-navigation",
    "agent-streaming",
    "hover",
    "window-resize",
    "font-zoom",
)
REVISION = "e7aeb804605e8b220d0213e47617e23a5c258b3b"


def positive_number(value):
    # Reject JSON booleans even though Python treats them as integers.
    return type(value) in (float, int) and math.isfinite(value) and value > 0


def summary(path):
    """Compute milliseconds per action, giving each sample equal weight."""
    data = json.loads(path.read_text(encoding="utf-8"))
    values = []
    for elapsed, count in zip(data["times"], data["iters"], strict=True):
        if not (
            positive_number(elapsed)
            and positive_number(count)
            and float(count).is_integer()
        ):
            raise ValueError(f"Invalid measurement in {path}")
        values.append(elapsed / count / 1e6)
    if not values:
        raise ValueError(f"Empty measurement in {path}")
    return {
        "median_ms": statistics.median(values),
        "min_ms": min(values),
        "max_ms": max(values),
        "samples": len(values),
        "iterations": int(sum(data["iters"])),
        "duration_s": sum(data["times"]) / 1e9,
        "counts": data["iters"],
    }


def ratio(gpui, ada):
    if not gpui or not ada:
        return None
    return ada["median_ms"] / gpui["median_ms"]


def run_process(command, cwd, folder, env):
    folder.mkdir(parents=True, exist_ok=False)
    print("Running", folder, flush=True)
    with (folder / "run.log").open("w", encoding="utf-8") as log:
        process = subprocess.run(
            command, cwd=cwd, stdout=log, stderr=subprocess.STDOUT, env=env, check=False
        )
    (folder / "exit.txt").write_text(str(process.returncode))
    if process.returncode:
        print(f"Exit {process.returncode}, see {folder / 'run.log'}", flush=True)


def reference_path(folder, case):
    return folder / "realisticui" / "frame" / case / "new" / "sample.json"


def run(args, cases):
    root = args.root.resolve()
    repo = root / "gpui"
    git = ["git", "-C", repo]
    revision = subprocess.check_output(git + ["rev-parse", "HEAD"], text=True).strip()
    if revision != REVISION or subprocess.check_output(
        git + ["status", "--porcelain", "--untracked-files=no"]
    ):
        raise ValueError(f"Expected clean GPUI checkout at {REVISION}")
    binaries = list((root / "target/release").rglob("realistic_ui-*.exe"))
    if len(binaries) != 1:
        raise ValueError(f"Expected one GPUI binary, found {binaries}")
    ada = root / "swift/x86_64-unknown-windows-msvc/release/RealisticUI.exe"
    if not ada.is_file():
        raise FileNotFoundError(ada)
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    config = {
        "gpui": REVISION,
        "ada_base": subprocess.check_output(
            ["git", "rev-parse", "HEAD"], text=True
        ).strip(),
        "ada_sha256": hashlib.sha256(ada.read_bytes()).hexdigest(),
        "gpui_sha256": hashlib.sha256(binaries[0].read_bytes()).hexdigest(),
        "fixture_sha256": hashlib.sha256(
            (root / "assets/fixture.json").read_bytes()
        ).hexdigest(),
        "platform": platform.platform(),
        "cases": cases,
        "order": ["gpui", "ada", "ada", "gpui"],
        "gpui_binary": str(binaries[0]),
        "ada_binary": str(ada),
        "samples": 20,
        "warmup_s": 1,
        "target_s": 4,
        "gpui_backend": "D3D11",
        "ada_backend": "SAGA Vulkan",
        "budget_ms": 1000 / 120,
    }
    (output / "config.json").write_text(json.dumps(config, indent=2))
    env = dict(
        os.environ,
        GPUI_BENCH_SCENE_STATS="1",
        BENCH_MEASUREMENT="wall-time",
        ADAENGINE_SAGA_WINDOWLESS="1",
        ADAENGINE_WINDOWS_RENDERER="vulkan",
    )
    for key in ("ADAENGINE_HEADLESS", "REALISTIC_UI_STREAM_SAMPLES"):
        env.pop(key, None)
    for pair, order in enumerate((("gpui", "ada"), ("ada", "gpui")), 1):
        for framework in order:
            folder = output / str(pair) / framework
            if framework == "gpui":
                command = [binaries[0], "--bench"] + ([args.case] if args.case else [])
                run_process(
                    command, repo, folder, dict(env, CRITERION_HOME=str(folder))
                )
            else:
                run_process(
                    [ada, root / "assets", folder, args.case or "all"],
                    Path.cwd(),
                    folder,
                    env,
                )


def evidence(output, pair, framework, case):
    folder = output / str(pair) / framework
    path = (
        reference_path(folder, case)
        if framework == "gpui"
        else folder / (case + ".json")
    )
    if (folder / "exit.txt").read_text().strip() != "0":
        raise ValueError(f"Failed process, see {folder / 'run.log'}")
    values = summary(path)
    values["raw"] = path.relative_to(output).as_posix()
    if values["samples"] != 20:
        raise ValueError("Expected 20 samples")
    if framework == "gpui":
        log = run_log(folder)
        header = (
            "GPUI bench report (all observed iterations): RealisticUi/frame/" + case
        )
        if header not in log:
            raise ValueError("GPUI validation report missing")
        report = log.split(header, 1)[1].split("GPUI bench report", 1)[0]
        count = re.search(r"window draw:\s+samples: (\d+)", report)
        gpu = re.search(r"GPU frame time:\s+samples: (\d+)", report)
        # Criterion 0.8.2 doubles the batch at each warm-up. The scene log
        # contains one line per fixture, including the 20 measured samples.
        batches = log.count(f"scene stats realistic-ui/{case}:") - 20
        if not count or not gpu or not (1 <= batches <= 40) or int(gpu[1]) <= 0:
            raise ValueError("GPUI draw evidence missing")
        values.update(
            draws_with_warmup=int(count[1]),
            gpu_samples_with_warmup=int(gpu[1]),
            warmup_actions=2**batches - 1,
        )
    else:
        data = json.loads(path.read_text())
        if (
            data["submissions"] != data["iters"]
            or data["warmupNS"] < 1e9
            or data["warmupActions"] < 1
        ):
            raise ValueError("Missing AdaUI submissions or warm-up")
        log = run_log(folder)
        adapter = re.search(r"Windows renderer: SAGA Vulkan \((.+)\)", log)
        if not adapter:
            raise ValueError("SAGA Vulkan adapter missing")
        values.update(
            adapter=adapter[1],
            start_steps=data["startSteps"],
            draws=sum(data["submissions"]),
            warmup_actions=data["warmupActions"],
            warmup_s=data["warmupNS"] / 1e9,
        )
    return values


def run_log(folder):
    return (folder / "run.log").read_text(encoding="utf-8", errors="replace")


def validate_phases(case, values):
    periods = {"hover": 48, "typing": 32, "font-zoom": 18, "window-resize": 32}
    period = periods.get(case)
    if period is None:
        return
    counts = values["counts"]
    starts = values.get("start_steps", [0] * len(counts))
    phases = {
        (start + step) % period
        for start, count in zip(starts, counts, strict=True)
        for step in range(min(period, int(count)))
    }
    if len(phases) != period:
        raise ValueError(f"Missing sample phases for {case}")


def diagnostic(case, gpui, ada):
    if gpui["draws_with_warmup"] != gpui["iterations"] + gpui["warmup_actions"]:
        return (
            f"Draw count differs: {gpui['draws_with_warmup']} draws, "
            f"{gpui['gpu_samples_with_warmup']} GPU samples, "
            f"{gpui['iterations'] + gpui['warmup_actions']} actions including warm-up"
        )
    if gpui["gpu_samples_with_warmup"] != gpui["draws_with_warmup"]:
        return "GPUI GPU samples differ from window draws"
    try:
        validate_phases(case, gpui)
        validate_phases(case, ada)
    except ValueError as error:
        return str(error)
    if case == "agent-streaming" and gpui["counts"] != ada["counts"]:
        return "Different paragraph growth across samples"
    return ""


def report(output):
    config = json.loads((output / "config.json").read_text())
    if config["gpui"] != REVISION:
        raise ValueError("Wrong GPUI revision")
    rows = []
    lines = [
        "# Realistic UI",
        "",
        (
            "Median ms/action [min, max] across 20 sample means. "
            "The reference budget is 8.33 ms. This is unpaced work through GPU submission."
        ),
        "",
        "| Pair | Case | GPUI (D3D11) | AdaUI (Vulkan) | AdaUI / GPUI | Notes |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for pair in (1, 2):
        for case in config["cases"]:
            row = {"pair": pair, "case": case, "ratio": None}
            notes, cells = [], []
            for framework in ("gpui", "ada"):
                try:
                    value = evidence(output, pair, framework, case)
                    row[framework] = value
                    cells.append(
                        "[{median_ms:.3f} ({min_ms:.3f}–{max_ms:.3f})]({raw})".format(
                            **value
                        )
                    )
                except (OSError, ValueError, KeyError, TypeError) as error:
                    notes.append(f"{framework}: {error}")
                    cells.append("unavailable")
            relative = "—"
            if not notes:
                warning = diagnostic(case, row["gpui"], row["ada"])
                if warning:
                    notes.append(warning)
                else:
                    row["ratio"] = ratio(row["gpui"], row["ada"])
                    relative = f"{row['ratio']:.2f}×"
            row["notes"] = ", ".join(notes)
            rows.append(row)
            lines.append(
                f"| {pair} | {case} | {cells[0]} | {cells[1]} | {relative} | {row['notes']} |"
            )
    lines.extend(
        [
            "",
            (
                "Pair 1 ran GPUI first. Pair 2 ran AdaUI first. "
                "A dash marks diagnostic or missing evidence. See [counts and durations](report.json), "
                "[settings](config.json) and each run.log."
            ),
        ]
    )
    (output / "report.json").write_text(json.dumps(rows, indent=2), encoding="utf-8")
    (output / "report.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(output / "report.md")
    return rows


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--case", choices=CASES)
    parser.add_argument("--report-only", action="store_true")
    args = parser.parse_args()
    if not args.report_only:
        run(args, [args.case] if args.case else CASES)
    results = report(args.output.resolve())
    if any("ada" not in row or "gpui" not in row for row in results):
        raise SystemExit(1)
