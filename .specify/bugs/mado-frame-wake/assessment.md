# Bug assessment for Mado frame wakeups

- **Slug** mado-frame-wake
- **Created** 2026-12-22
- **Source** [Ada PR #259](https://github.com/AdaEngine/Ada/pull/259)
- **Host and retrieval** github.com, allowlisted
- **Verdict** valid
- **Severity** medium
- **Result**: in-contract

## Report and reproduction

- Browser presentation suspends when the mounted canvas loses its host element.
  Remove that element from the running AdaWebPlayer page and count Mado animation
  frame callbacks after SAGA retires the surface. The idle loop should stop until
  an external event. Reattach the same host and wait for another presented frame.
- Windows frame pacing discards input wakes. Run with a 1 Hz frame policy, queue
  a Win32 key event 200 ms into the wait and check whether Ada consumes it in the
  next 600 ms. The timer alone cannot reach that deadline.

## Cause and repair

`BrowserMadoWindowManager.requestFrames()` wakes Mado when it has no drawable
canvas. `proxyWakeUp` yields into the update loop, which calls `requestFrames()`
again. Stop scheduling frames while there is no drawable and schedule a redraw
when the canvas becomes drawable after retirement. Preserve browser frame pacing
for animation-frame-driven updates.

`WindowsApplication.run` discards every wake until the configured deadline. Track
whether a native event arrived since the preceding update began, and let that event
end the wait. Keep stale timer signals subject to the deadline and retain one
serialized update loop. Both repairs implement FR-003 in
[the Mado migration spec](../../../specs/014-mado-platform/spec.md).
