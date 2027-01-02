# Bug Fix: Expose POSIX declarations to the Linux gamepad backend

- **Slug**: linux-gamepad-strict-c-build
- **Fixed**: 2026-12-28
- **Assessment**: ./assessment.md
- **Status**: applied

## Changes

`Sources/CGamepad/LinuxGamepad.c` requests POSIX.1-2008 before its first include. The macro stays inside the Linux-only compilation guard. The gamepad inputs, polling logic, and device open flags remain as specified.

A Swift Testing case covers an event queued for a departed gamepad whose slot
has been reassigned. It checks both a changed gamepad name and a newer generation
of the same model. Each case verifies that stale presses are dropped and both
edges from the current gamepad reach the action parser.

## Local verification

- Pinned Swift 6.3.2 Clang with `-std=c17 -Wall -Wextra -Werror -fsyntax-only` compiled the translation unit successfully. The original source reports the same five missing POSIX declarations as both CI jobs.
- `ADAENGINE_HEADLESS=1 swift build --jobs 4 --scratch-path .build-tools/linux-swift --target CGamepad` passed on Ubuntu 24.04 in WSL.
- A linked C17 smoke program created an evdev reader, polled with zero output capacity, and destroyed the reader successfully.
