# WGSL compiler stack exhaustion during native rendering

- **Result**: in-contract

Dynamic GI, screen probe, and surface cache scenes can terminate the test process on macOS while creating a valid PBR shader variant. The crash report places `WGSLParser.prefix()` in the guard page of a 544 KiB Swift cooperative worker stack. The recursive parse path is reached by the production WESL linker and by subsequent native stage compilation. Enlarging the shell's main-thread stack limit did not change the cooperative worker's stack.

Supply sufficient native stack space to AdaEngine's synchronous SAGA compiler entry points on Apple platforms. Preserve source, parser budgets, diagnostics, and native render and compute behavior. Verify the same scene on the real Metal device and rerun the GPU suite.
