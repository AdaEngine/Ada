# Reproduce the Liquid Glass checks

Use the pinned Windows Swift toolchain and a Release SAGA Vulkan build. Save the original `Sources/AdaCorePipelines/Assets/Shaders/glass.wesl` from revision `29a83cfb9` to an absolute path outside the source tree. Run the existing GPU validator from a Windows developer shell with the native Swift compiler on PATH.

```bash
export ADAENGINE_GLASS_REFERENCE_SHADER=/absolute/path/glass-original.wesl
export ADAENGINE_GLASS_CAPTURE_DIRECTORY=/absolute/path/glass-captures
export ADAENGINE_GLASS_GPU_BENCHMARK=1
export ADAENGINE_SWIFT_CONFIGURATION=release
ADAENGINE_GPU_TEST_FILTER=GlassGPURenderingTests bash script/validate_gpu.sh
```

Create the capture directory before running. The fixture verifies both background phases and compares current and reference pixels. It reports GPU medians and p95 for one surface, overlapping controls and an empty control, including the capture work. Keep other GPU workloads idle. Record the machine, driver, drawable size, scale and raw timings.

Run `bash script/validate_gpu.sh` with the filter and reference variables unset for the serialized shader, sprite and golden coverage. Use the [Studio performance guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWindowsPerformance.md) for per-window presentation evidence using PresentMon on Windows.

The [local Windows evidence](../../.build-tools/glass-evidence/windows-results.md) contains the three series of paired GPU measurements, their capture areas, the image comparison and the application validation status. The report and raw data are generated in the worktree and kept out of version control.
