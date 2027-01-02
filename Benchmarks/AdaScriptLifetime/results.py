"""Sample validation and paired comparisons for the AdaScript lifetime experiment."""

from __future__ import annotations

import math
from dataclasses import dataclass
from statistics import median


@dataclass(frozen=True)
class Sample:
    backend: str
    case: str
    index: int
    result: int
    work: int
    ms: float
    collections: int | None = None
    gc_ms: float | None = None
    reset_ms: float | None = None


@dataclass(frozen=True)
class Series:
    """One completed process run with its independent oracle."""

    backend: str
    case: str
    expected: tuple[tuple[int, int], ...]
    samples: tuple[Sample, ...]

    def __post_init__(self):
        if not self.expected or len(self.samples) != len(self.expected):
            raise ValueError(f"{self.case}: wrong sample count")
        for index, (row, wanted) in enumerate(zip(self.samples, self.expected, strict=True), 1):
            if (row.backend, row.case, row.index) != (self.backend, self.case, index):
                raise ValueError(f"{self.case}: unexpected sample identity at {index}")
            result, work = wanted
            if row.result != result:
                raise ValueError(f"{self.case}: result {row.result} at {index}, expected {result}")
            if row.work != work:
                raise ValueError(f"{self.case}: work {row.work} at {index}, expected {work}")
            times = (row.ms, row.gc_ms, row.reset_ms)
            if any(v < 0 or not math.isfinite(v) for v in times if v is not None):
                raise ValueError(f"{self.case}: invalid time at {index}")


@dataclass(frozen=True)
class Comparison:
    baseline: tuple[float, ...]
    replay: tuple[float, ...]
    old: tuple[float, ...]
    new: tuple[float, ...]

    def __post_init__(self):
        if not self.baseline or not self.replay or not self.old or len(self.old) != len(self.new):
            raise ValueError("Missing or incomplete paired measurements")

    @property
    def delta(self):
        return median(self.new) - median(self.old)

    @property
    def saved(self):
        old = median(self.old)
        return -100 * self.delta / old if old else None

    @property
    def noise(self):
        spread = max(self.baseline) - min(self.baseline)
        drift = abs(median(self.baseline) - median(self.replay))
        return max(spread, drift)

    @property
    def verdict(self):
        change = self.delta
        blocks = zip(self.old, self.new, strict=True)
        if abs(change) <= self.noise or any((b - a) * change <= 0 for a, b in blocks):
            return "inconclusive"
        return "lower" if change < 0 else "higher"
