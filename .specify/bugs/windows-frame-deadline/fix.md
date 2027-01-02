# Honor short Windows frame deadlines

The frame loop uses a one-shot timer and an asynchronous stream shared with native window events. On the measured Windows host a 1 ms dispatch timer wait took nearly a refresh interval. Also, a stale or early signal could leave the consumer waiting for a one-shot that had already fired.

Use an automatically resetting high-resolution waitable timer for short remaining delays. A thread pool wait only signals the existing stream. The window loop rechecks the absolute deadline and re-arms if needed. Native events still interrupt the delay. The existing dispatch timer handles longer waits and serves as fallback when native setup or scheduling is unavailable. This keeps the application frame limit and avoids a spin loop or a system timer resolution change.

The owner detaches the wait and drains native callbacks before releasing their context and the timer handle. Callbacks do not require the main actor. No platform change outside the Windows application loop.

## User documentation

This is an internal correction to the application frame pacing contract. Existing API, frame cap, project settings and launch instructions are unchanged. No new user guide or configuration is needed.
