# Bug Verification: Mobile Community Play

- **Slug**: mobile-community-play
- **Tested**: 2026-12-30
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

## Android reproducer

On the pre-port build, Play fetched Sky Sprout and failed to display its scene. The native log reported "Android NativeActivity supports one window per activity". The same real touch and screenshot assertion passed after the in-place fix and again after playing both games with cached packages.

## End-to-end evidence

Built AdaStudioMobile for the Android 15 x86_64 emulator (1080 by 1920) from 57c6f0499 plus the local worktree changes. The standard APK showed the empty public Community state. A separately signed test copy used a loopback catalog serving the supplied games. No cloud writes. The app code and resources were identical.

From Projects, opened Community, selected each card and tapped Play. In Sky Sprout (API 1) the three seed slots filled in sequence and the character reached the gate. Restart cleared the slots. Close returned to the same detail. In Jump Bud (API 2) three touch jumps cleared the obstacles and displayed the check mark. Android Back restored its detail. Reopened each game, restarted Jump Bud during a jump, returned to the catalog and switched back to Projects. On replay each package manifest was fetched again without repeated game source or scene downloads.

Across the first 26 checkpoints (launch through studio-final, before separate regression runs), dumpsys reported the same single focused Window 72b8be7, StudioActivity record 1417e88, task 9 and process 2270. The activity event log contained no subsequent creation, crash or ANR for this run.

## Regression checks and limits

Added the native recheck and dismissal case to EditorCommunityUITests and the resource versus console case to EditorCommunityNativeTests. Updated the mobile shell snapshot fixture. The API 2 fixture creates a scriptable Marker to force object VM creation alongside the system using Input. The two games only declare systems. A compiler smoke run covered both game sources, loop instrumentation, and rejection of input(), bare input, System.input(), exit() and Fiber.abort(). The Android result above is independent of the full contributor review, Windows test build and untested Apple platforms. A strict lint comparison found 38 diagnostics already present in the two original files and no new ones.

Restart, replay, detail return, catalog return and final Projects screenshots all matched their respective starting PNG bytes. Local evidence under the host QA directory native-adaai-chat/qa/main/community includes build1.log, logs/identity2.jsonl, logs/journey2.log, logs/requests.log, logs/policy.log, screenshots and the numbered PNG gallery.
