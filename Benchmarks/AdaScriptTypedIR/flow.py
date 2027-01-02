"""Four-way typed control-flow comparison. Reuse 098's host, oracle and timing protocol."""

import argparse
import itertools
import random
import runpy
import statistics
from pathlib import Path

driver = runpy.run_path(str(Path(__file__).with_name("run.py")))
read, write = driver["read"], driver["engine"].write_json
require, measure = driver["require"], driver["measure"]
modes = {"ordinary": None, "A": "typed-llvm", "control": None, "B": "typed-llvm", "C": "typed-llvm", "D": "typed-c"}


def estimate(blocks, keys="ABCD"):
    rng = random.Random(101)
    results = {}
    for case in driver["CASES"]:
        runs = [block["series"] for block in blocks if block["case"] == case]
        require(len(runs) >= 12, "Incomplete measurements")
        result = {}
        for metric in ("median", "p95"):
            result[metric] = {k: statistics.median(s[k][metric] for s in runs) for k in keys}
            for first, second in itertools.combinations(keys, 2):
                delta = [s[second][metric] - s[first][metric] for s in runs]
                change = [100 * (s[second][metric] / s[first][metric] - 1) for s in runs]
                samples = sorted(statistics.median(rng.choices(change, k=len(runs))) for _ in range(20000))
                result[first + second + "_" + metric] = dict(
                    ms=statistics.median(delta),
                    percent=statistics.median(change),
                    interval=[samples[499], samples[19499]],
                )
        results[case] = result
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("phase", choices=("freeze", "build", "compare"))
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--world", type=Path, default=driver["WORLD"])
    args = parser.parse_args()
    out, world = args.out.resolve(), args.world.resolve()
    scalar = out / "scalar"
    build, verify = driver["build_variant"], driver["verify"]
    if args.phase == "freeze":
        out.mkdir(parents=True)
        write(out / "machine.json", driver["engine"].environment())
        for key in ("ordinary", "A"):
            build(out / key, world, modes[key], "flow", baseline=True)
            verify(out / key, "flow")
        measure(out, world, "baseline", [("ordinary", "A"), ("A", "ordinary")] * 3)
        build(scalar / "A", world, "typed-llvm", True)
        verify(scalar / "A", True)
        measure(scalar, world, "baseline", ["A"] * 3)
        return
    require(len(read(out / "baseline/blocks.json")) == 18, "Missing baseline")
    require(len(read(scalar / "baseline/blocks.json")) == 9, "Missing scalar baseline")
    verify(out / "A", "flow")
    verify(scalar / "A", True)
    if args.phase == "build":
        for key in ("control", "B", "C", "D"):
            print(f"Building {key}", flush=True)
            build(out / key, world, modes[key], "flow", inline="off" if key == "B" else "auto")
        build(scalar / "C", world, "typed-llvm", True)
        return
    verify(scalar / "C", True)
    for key in modes:
        verify(out / key, "flow")
        for name in ("frame", "chunks"):
            for suffix in [".gravity", ".c"] if key == "control" else [".gravity"]:
                file = name + suffix
                require((out / key / file).read_bytes() == (out / "ordinary" / file).read_bytes(), file)
    measure(out, world, "default-check", [("ordinary", "A", "control", "B", "C", "D")])
    # Each position and ordered pair occurs equally often.
    orders = ["".join(order) for order in itertools.permutations("ABCD")]
    random.Random(101).shuffle(orders)
    blocks = measure(out, world, "comparison", orders)
    regression = measure(scalar, world, "comparison", ["AC", "CA"] * 6)
    write(
        out / "results.json",
        dict(
            measured=estimate(blocks),
            scalar=estimate(regression, "AC"),
            build={k: read(out / k / "metrics.json") for k in modes},
        ),
    )


if __name__ == "__main__":
    main()
