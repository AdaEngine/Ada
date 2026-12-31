# The hosted contributor gate has no runtime check for scene bindings

- **Result**: in-contract

The contributor profile requires a runtime smoke test for changes under Sources/AdaUI/Scene. The quality job selects the iPad command for those paths but provides no runtime recipe. Running its selection block with the actual change list reproduces an absent runtime command, so the required check would remain blocked even after the test suites pass.

Select the existing scene binding, hierarchy, animation and extraction tests in the hosted Swift build when the changed paths include scene bindings. Keep the existing higher-priority recipes, runner permissions, platform, dependency and GPU checks. Inspect the selected commands for both the complete change set and an isolated scene binding edit, and execute the selected Swift tests locally.
