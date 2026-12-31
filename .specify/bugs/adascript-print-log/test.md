# Verification

- **Result**: verified

The original Windows contributor run failed one of 3,925 tests. The standalone
AdaScript standard library suite reproduced the same failure. The extended
regression test recorded three failed expectations before the fix.

The focused Swift Testing run linked the changed prelude and suite with the
clean Windows build's remaining modules. All three tests passed on Green and
again on Refactor. The focused run is separate from the required full
branch verification.
