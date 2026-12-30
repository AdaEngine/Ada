# Android Studio stalls on cold launch

- **Source**: Studio emulator QA and user report
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Symptom and reproduction

Cold-start the debug Studio APK on the Android 15 x86_64 emulator with saved
projects. Under parallel CPU load the system reports input dispatch timeout
waiting for FocusEvent(hasFocus=true) after 5005 ms. On a quiet launch the
native window was ready at 08:19:18.202 but the first active frame started
at 08:19:22.907. Activity Manager reported only 654 ms.

## Root cause and remediation

Simpleperf attributed 78% of sampled main-thread CPU time to built-in
shader loading from plugin setup. WindowGroup installs the complete game
renderer even for the Studio navigation UI, which has only a 2D camera.
Keep the Android Studio host lightweight. Preserve the normal game defaults
and the editor viewport's own 3D plugins. Check whether first project open
needs additional work to keep the looper responsive.

## Risks and verification

Check cold launch with and without contention, first project open, Play,
navigation, rotation and resume. Preserve asset loading and check for ANRs,
crashes and rendering failures. Do not clear existing projects or change
Android input timeouts.
