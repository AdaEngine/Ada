# Mado integration state

- The desktop host owns the native event-loop session and a registry keyed by Mado window ID. It accepts typed commands, queues batches of value events, and drains commands when the loop's proxy wakes it.
- Ada's window manager associates each live Ada window with a Mado ID and the latest logical bounds, physical size, scale and focus. Closing removes event routing immediately. Native destruction follows the render surface's retirement. Re-created surfaces receive a fresh registration or generation before rendering resumes.
- The update driver receives native events, explicit redraws and deadlines. It coalesces requested updates until the current update completes. Render eligibility continues to use Ada's `WindowFrameRequests` and drawable availability.
- `AppWorlds` and AdaUI state stay on their existing actor boundaries. The native owner thread accesses its native objects directly. Cross-thread values carry IDs, event payloads, and explicitly leased handles.
