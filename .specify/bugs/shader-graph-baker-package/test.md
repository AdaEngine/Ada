# Build the Shader Graph baker in its owning package verification

- **Slug** — shader-graph-baker-package
- **Tested** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

The staging regression failed because a copy of the complete command-line program lived in a foreign Swift package. Direct compilation of the old source set under that identity also reproduced the package-level protection errors. The isolated support module and both test files now type-check against the engine.

## Checks performed

Windows x86_64, Swift 6.3.1, Debug build. Run the staging checks on any host. Use the job entry point on macOS with Xcode.

~~~sh
python -m unittest script.test_gpu_validation_package
# In the Apple validation job with RUNNER_TEMP set
bash script/shader_graph_apple_validation.sh cpu-baker "$RUNNER_TEMP/cpu-evidence"
~~~

The three staging tests passed. SwiftPM built the real AdaShaderGraphBaker product from the dependency graph on Windows. With a local failing process for the large standard-error fixture, the staged package passed 53 tests in 12 suites. This includes Unicode paths, missing resources and texture overrides. Native Xcode execution belongs to the Apple validation job.
