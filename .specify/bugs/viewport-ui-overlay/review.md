# Independent review — viewport UI overlays

Reviewer: separate subagent context, static read of the diff (no build).

Findings and disposition:
1. Stale docs (`build-play.md`, `MobileAgentTools.md`) — fixed.
2. GPU pixel test not run by any script — `ADAENGINE_VIEWPORT_OVERLAY_GPU=1` and the suite added to `script/validate_gpu.sh`; plugin-inert/once test added.
3. Guard depends on plugin order; double add — double add guarded and tested; ordering documented on the plugin and in UIScenes.md.
4. Cursor/IME services absent — documented limit.
5. Frame completion signalled before the overlay buffer commits — not fixed, recorded as unverified in test.md.
6. Keys also reach the game — documented limit.
7. "frame coordinates" claim in the skill — removed.
8. Only the largest camera texture receives the overlay — documented limit.
9. One possible wrong frame after a resize — accepted.
