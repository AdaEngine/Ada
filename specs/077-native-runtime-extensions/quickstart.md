# Windows acceptance quickstart

Use the pinned Windows toolchain and a staged standalone Ada Studio x64 build. Build the two C examples with the repository's `Tools/NativeExtensions/package_extension.py` instructions. Open Project → Project Settings and install both ZIPs in Native Extensions in one disposable AdaScript project.

Enable the two packages, approve their identities, and start Window Play with the provided AdaScript sample. Confirm the sample prints both expected values and compare them to the static completion and diagnostics for each imported namespace. Record initialization and shutdown from the example log.

Export to Windows through the existing game export action. Copy the complete distribution to a different directory and run from an unrelated working directory. Compare outputs and confirm the player executable matches the tested host build. Repeat after disabling one package with its import removed. Move an enabled project to a fresh Windows profile and verify the consent gate. Use the owning Swift Testing suites for malformed archives, replacement rollback, static declaration diagnostics and session failures.
