# GPU validation

On physical Apple hardware, run `swift test --filter metalFragmentRayQueries` in SAGA. Expect both a hit and a miss with the resulting pixels read from a real render target.

From the AdaEngine root, select the Swift 6.3.2 toolchain and run `script/validate_gpu.sh`. For iteration use `ADAENGINE_GPU_TEST_FILTER='MetalFX|HardwarePathTracing'`. Set `ADAENGINE_SAGA_PACKAGE_PATH` to an absolute SAGA candidate checkout while verifying both repositories. Inspect actual scaler and traversal status, output readback, and coverage of resets and software and portable fallbacks. Run the complete validation command before reporting broad parity.
