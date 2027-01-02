# Bug Verification: Linux gamepad backend compiles in strict C17

- **Slug**: linux-gamepad-strict-c-build
- **Tested**: 2026-12-28
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

## Checks

Executed on Ubuntu 24.04 in WSL using pinned Swift 6.3.2 and its bundled Clang.

| Check | Result | Evidence |
|---|---|---|
| Strict C17 compile reproduction | Passed | The original source reports the same five missing Linux declarations as CI. The fixed source passes `-std=c17 -Wall -Wextra -Werror -fsyntax-only`. |
| Linux evdev smoke | Passed | A C17 executable creates a reader, polls with zero output capacity, and destroys the reader. |
| Headless SwiftPM builds | Passed | Targets `CGamepad`, `AdaEnginePackageTests`, and `TextureAtlasBuilderTool` build. |
| Gamepad regression suite | Passed | The original suite reported 10 tests. With the new gamepad replacement case, the focused run reported 11 tests in 3 suites. |
| Default engine test suite | Passed | Swift Testing reported 3,811 tests in 676 suites with `swift test --skip-build --no-parallel`. The usual conditionally disabled tests stayed skipped. |
| Native Vulkan compilation | Passed | `ADAENGINE_HEADLESS=0 swift build --target AdaRender`. |
| Native Linux Studio extension suites | Passed | Swift Testing reported 12 tests in 2 suites with the normal conditional panel skip. The signed worker lifecycle test passed with the Go fixture. |

## Mutation checks

The original gamepad suite detected replayed transitions after gameplay resumed
and discarded analog updates. It passed when the gamepad connection check was
removed from the pending transition loop. With the new case, that mutation
caused four expected assertion failures across changed-name and changed-generation
replacements. The full focused suite passed again after restoring the source.

The contributor workflow suite also detected four temporary mutations covering
blocking prerequisites, retained-log integrity, diagnostic priority, and
diagnostic deduplication. The unmodified contributor and publication suites
reported 124 passing tests.

## Windows follow-up

The engine test build and full Windows run passed with Visual Studio 2022
Build Tools 14.44. Swift Testing reported 3,834 tests in 683 suites and passed
both cases in the new gamepad test.

The initial full Studio run reported four issues. Three AdaScript export and tooling
checks required the local Gravity compiler executable. The fourth missed an
intermediate project-tree animation frame. A focused rerun after compiling the
repository's Gravity executable passed those four checks and reported 70 tests
in three suites.

The initial Windows Ada Review was blocked. Its SwiftLint analyzer selected zero source
files from the Windows compiler log, and its Studio subprocesses had no local
engine path for AdaMCP. The separate Studio build and rerun used the local path.
The [SwiftLint repair and verification](../windows-swiftlint-compiler-log/test.md)
record the follow-up for the compiler log.

The final serial Windows Ada Review used the compiled Gravity executable and
the local AdaMCP dependency. Swift Testing reported 2,246 Studio tests in 390
suites, including the four previously failing checks. Both the engine and
Studio suites passed, and the independent review and Ada Done checks completed.

The original compile failure is verified fixed locally. The smoke exercised the
evdev reader lifecycle without connected hardware. Hosted verification of this
change remains pending.
