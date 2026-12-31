# Bug Fix: Play native Community games in mobile Studio

- **Slug**: mobile-community-play
- **Fixed**: 2026-12-30
- **Assessment**: ./assessment.md
- **Status**: applied

## Cause

Play sent a verified native publication to the link router, which attempted to open a second window on Android's single-window NativeActivity. Once presented in place, the default script policy also rejected the declared Input resource used by the two touch games.

## Changes

The phone root and iPad home shell own an optional game. The detail assigns the publication returned by the existing recheck to that selection. The home tabs present the existing player as a full-screen cover with the same client. Close dismisses the cover and Android Back clears this selection before any other navigation. The retained detail stays under the player. Browser links and the separate preview entry point retain their routes. The two player buttons use the theme surface and 44-point minimum touch targets.

Both the object catalog and startup plugin use the existing bounded project Input policy. Object source validation now forwards that setting. The default strict policy, forbidden console calls, native extension restrictions, VM safeguards, integrity checks, private asset roots and teardown remain in effect. The budget stays at 50,000 checkpoints and 0.05 seconds per callback.

## Scope

Ported to main 57c6f0499 with the current tabs, chat state and cold launch changes intact. No changes to the games, backend, production server configuration or project data. The test server override lives only in the local emulator harness.
