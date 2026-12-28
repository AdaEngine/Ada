# Bug Assessment: Linux gamepad backend fails in strict C17 mode

- **Slug**: linux-gamepad-strict-c-build
- **Assessed**: 2026-12-28
- **Verdict**: confirmed
- **Severity**: high
- **Result**: in-contract

## Reported symptom

Both SwiftPM jobs in [Ubuntu CI at `351e1f61e`](https://github.com/AdaEngine/Ada/actions/runs/52161997600) stop compiling `CGamepad` before running their tests. The engine and the native Linux Studio extension jobs report the same five C diagnostics.

## Reproduction

Run `clang -std=c17 -Werror=implicit-function-declaration -fsyntax-only -ISources/CGamepad/include Sources/CGamepad/LinuxGamepad.c` on Ubuntu. The pinned Swift 6.3.2 toolchain's Clang reproduces all five diagnostics locally: `clock_gettime`, `CLOCK_MONOTONIC`, `readlink`, `O_CLOEXEC`, and `O_NOFOLLOW` are unavailable.

## Root cause and preferred fix

SwiftPM selects `.c17`. In strict C mode, glibc exposes these POSIX APIs when the translation unit requests POSIX.1-2008 before including any headers. Set `_POSIX_C_SOURCE` in `Sources/CGamepad/LinuxGamepad.c` within its existing Linux-only guard. Preserve the deployment target, compiler standard, nonblocking opens, and existing descriptor flags.

## Verification

Re-run the same compiler invocation on Ubuntu, build the SwiftPM target, and run the existing input and root test suites where possible. Record this compile regression separately from behavioral TDD. Try mutations of the existing portable gamepad sampling path on a disposable copy after the baseline passes.
