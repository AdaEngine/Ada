# Studio Android camera and credential fixes

The Android viewport calls `Android.asinf` and `Android.expf` with the original Float inputs. Other targets continue to use their existing Float overloads.

The Android plugin credentials actor uses the MainActor executor. Its storage write and delete closures are statically MainActor-isolated on Android. The actor enters those closures synchronously, preserving the existing ordering of cached state and storage updates. The other platforms keep their previous actor executor and storage closure types.

Android bq #408 supplies the pre-fix compiler diagnostics. The isolated SwiftPM check compiled the actual credential implementation with its Android branches selected, replacing only the JNI boundary with a MainActor-checking in-memory fixture. Four existing credential tests and the Android platform-store mutation check passed. The native Android build and package check are tracked by bq #417.
