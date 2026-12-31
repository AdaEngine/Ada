# Mobile Studio empty screens, game downloads and player menu

**Work item** 084-mobile-community-experience · Improvement · 2026-12-30 · Draft for approval

A creator should know what to do on an empty screen. A player should know whether their game is downloading, checking files or starting. During play the game gets the full surface with one small Ada button.

## User Scenarios & Testing

### 1. Start with an empty library or catalog (P1)

Open Projects on a phone with no projects. A small blue cube illustration, one short explanation and **New game** sit together in the available space above the tabs. Tap once to create and open a project through the existing flow. Returning to a populated library restores the normal header action and grid.

Open Community when the service reports zero games. An orbiting globe illustration, a brief explanation and one **Refresh** action replace the unused discovery controls. Refresh after games appear to restore normal browsing. If a query hides existing projects or games, keep the query visible and offer **Clear search** to restore results.

### 2. Know what happens after Play (P1)

Tap Play on a native title with a slow connection. Show immediate activity while rechecking the publication. Show its cover or a local fallback, title and loading indicator while checking the package. Display a download icon, progress bar, percentage, downloaded and total sizes, and **Cancel** when bytes are needed. Show a short starting state as the scene becomes ready. Repeat on a warm cache, interrupted connection and changed release.

### 3. Manage a running game in place (P1)

Start a game. Tap the single Ada menu button over the scene. The sheet shows the game's identity, Settings, Restart, Leave game and Resume. Change the button side, resume, reopen, restart and exit to the original detail. Repeat with Android Back at each depth. Check a connected room separately.

### Edge cases

- A failed refresh offers Retry. Preserve existing results where available. Loading and errors never masquerade as an empty catalog.
- Missing cover art does not block Play. Do not divide by zero, delay a cache hit, or report invented progress. A cancelled or superseded attempt cannot show an error, launch a late scene or change the next attempt's progress.
- A connected room remains live behind the menu. Preserve the room code, connection monitoring and room-ended recovery. Communicate that play continues. Disable Restart in a connected room.
- Keep exit available while loading, choosing a multiplayer mode, or recovering from an error. Hide inapplicable game controls.

## Requirements

### Functional requirements

- **FR-01** Share a centered empty-state layout, without a surrounding card. Use one primary action per empty screen and keep Studio navigation available. Keep populated screens, authentication and project creation behavior intact.
- **FR-02** Distinguish a genuinely empty collection, no matches, initial loading and a failed request. Clear search preserves the selected tab and sort order.
- **FR-03** Once the release manifest and cache have been checked, report cumulative bytes received for missing or invalid package files against their declared total size. Exclude valid cached files, cover art and metadata. Advance during large individual files. Display an indeterminate indicator for work of unknown length. A complete transfer still requires verification before launch.
- **FR-04** Cancel and Android Back during transfer stop work, clear unfinished data and return to the same card. Errors offer a fresh retry or return. Preserve all existing release, file integrity, cache isolation, download limit and scripting restrictions.
- **FR-05** The running mobile player uses one safe-area-aware floating button. Remove the persistent title, Close and Restart strip. Opening the sheet keeps the scene alive, gates local gameplay input and pauses solo simulation. Resume, the sheet close control and outside dismissal restore play without delivering the dismissal touch to the game.
- **FR-06** Settings allow left or right placement and, when isolated game audio is available, a game sound toggle. Restore the authored volume on unmute. Keep preferences through restarts of the same session and discard on exit. Never change device or Studio volume.
- **FR-07** Restart uses the existing checked reload and mode selection behavior. Leave game dismisses the player to its card. Back goes from Settings to the menu, from the menu to play, and from play to the same game detail. Preserve the Android window, activity and tab state.
- **FR-08** Use Studio's mobile theme, title and body fonts, Material Symbols and localized Russian and English text. Respect safe areas, orientation and larger text. Permit scrolling on short displays. Provide accessible names, feedback, focus restoration, readable progress and touch areas of at least 44 by 44 logical points.

### Key entities

A collection has availability and query state. A launch attempt belongs to one checked release, with its own progress, cancellation and staging lifetime. The active game owns its menu and temporary preferences.

## Success Criteria

- A first project can be created with one tap. A successful empty catalog has one refresh action and no irrelevant filters. A no-match result can be cleared with one tap.
- A throttled single-file download shows multiple increasing intermediate values matching observed bytes. Partial cache, full cache, offline, cancellation, retry and release replacement behave as described. A completed cache hit makes zero game payload downloads.
- The player has one visible Studio control during gameplay. Opening and closing its menu ten times produces zero unintended in-game actions, restarts or additional windows. A solo scene stays still while covered and resumes at its previous position.
- Finish both Sky Sprout and Jump Bud by touch on Android. Verify Settings, Resume, Restart, Leave, Android Back, replay and the focused activity and window. Inspect both languages on narrow and wide layouts. Check the shared Apple surfaces on supported hosts and report gaps.

## Assumptions

The proposal covers mobile Projects where the phone library is used, Community and its native player on Android and Apple mobile layouts. Desktop, external browser games, private preview windows, editor Play tools, cloud publication and authored game UI keep their current behavior. Menu position and per-game sound are proposed settings. No new cloud preferences are needed.

## AdaEngine Design

**Visual proposal v1** · [Main screens](mobile-states.png) · [Search, cache, failure and settings](mobile-details.png) · [English](mobile-en.png). Pending human approval. The mockup uses sample screens and simulated download numbers.

Use the current Studio mobile controls and black canvas. The single-entry menu follows the requested Roblox interaction. The settings grouping was informed by [Brickstage Arcade](https://opengame.io/gui?set=brickstage-arcade&screen=settings). Studio styling stays consistent with the neighboring project browser and mobile Play controls. A permanent toolbar takes away game space. A timer-based progress bar would misrepresent cache hits and stalled transfers.

The mobile library and catalog own the empty views. The Community player owns the sheet and loading presentation. Existing Community networking and package storage remain responsible for measured transfer progress, cancellation and release verification. Retain the current in-place presentation and the independent preview route. Preserve chat, cold-start and other local changes on main 57c6f0499.

**Guide delivery** · Update the existing mobile creator and player guidance in `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioMobileWorkspace.md` and `StudioAndroidMobile.md` with links from the Studio topics in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`. Cover first creation, Play, cancel and retry, cached replay, menu settings, room restrictions and exit. Exercise that example against a controlled catalog. Check the DocC links, guide checks and applicable offline documentation generation and verification.
