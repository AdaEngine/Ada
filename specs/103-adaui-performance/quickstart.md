# Reproduce the comparison

Follow the [Windows setup](../../Sources/AdaEngine/AdaEngine.docc/Articles/Developers/RealisticUIBenchmark.md).
Preserve the original release before rebuilding, run smoke on each variant, and compare the
nine GPU captures. Keep diagnostics disabled for these measurements.

```powershell
python Benchmarks/RealisticUI/compare.py $root "$root/scroll-after" --case editor-scroll
python Benchmarks/RealisticUI/compare.py $root "$root/suite-after"
```

Check raw sample means and GPU counts. Use the guide's word replay step on each GPUI pair
for chat. Report both ratios and expose cases with different input or redraw counts.
