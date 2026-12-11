# CORTAO Android build selects incompatible trigonometric overloads

- **Result**: in-contract
- **Created**: 2026-12-11

Android build queue job #407 failed to compile `CortaoOccluderTable.rayDirection`. The inputs and output use Float, but the explicit Foundation symbol lookup exposes incompatible overloads in the Android SDK.

Use the existing Float overloads declared by the Math module. They call the single-precision platform functions and preserve the table geometry and storage. Validate the existing cone-geometry behavior, retry the Android Studio APK through bq and check the package if it builds.
