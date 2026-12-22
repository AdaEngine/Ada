# Studio Android camera and credential compilation

- **Result**: in-contract

Android bq #408 compiled CORTAO and reported unsupported Float overloads for asin and exp in the session viewport camera. Keep the existing Float calculations and use the explicitly single-precision Android math functions on that platform.

The Studio plugin credentials actor also tried to call Android's MainActor-only credential writes from a synchronous nonisolated closure. Keep the credential actor's synchronous operation ordering and run it on the MainActor executor on Android, with the storage mutations statically isolated to MainActor. Verify compilation through the real Android package and inspect the APK after a successful build.
