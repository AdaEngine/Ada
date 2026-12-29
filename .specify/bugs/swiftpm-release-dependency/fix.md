# SwiftPM Release Dependency Repair

AdaEngine compiles the vendored Gravity runtime, AOT library and macro as targets in the source-control package. The package also owns the AdaStudioCore target used by web player and editor builds. The existing source files and module names remain the same. An explicit `ADAENGINE_GRAVITY_PACKAGE_PATH` still selects a separate package for local development and SDK builds.

Desktop Studio, legacy Studio Web, Apple project generation, native export manifests and shader-graph validation consume the products from their owning engine package. Studio launchers avoid passing build-time Gravity and SAGA package overrides into new project builds. The bundled build SDK remains discoverable through its existing manifest.

`script/check_swiftpm_consumer.py` creates a standalone source-control consumer and exercises SwiftPM and the AdaScript build plugin. The Linux launcher regression runs the generated launcher with an SDK and checks the process environment.
