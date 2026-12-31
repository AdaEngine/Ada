# Windows short frame waits miss their intended deadline

- **Result**: in-contract

The window loop arms a one-shot dispatch timer and consumes asynchronous timer and native event signals. A frame completing just under the 60 Hz limit can leave only one millisecond to wait. Timers may oversleep or send an early wake. Waiting a second time without rearming a consumed one-shot can stall until unrelated input.

After the script HUD fix a Windows Release Player at 20 actors showed repeated 11–15 ms gaps and an isolated 368 ms gap after a 15.44 ms update. Its FPS was lower than the slower CPU implementation. Verify actual short waits and the original Player workload. Preserve configured frame limits, native event wakeups, long idle waits, independent progress during modal dialogs, and fallback operation when precise timers are unavailable. This is a fix to existing scheduling semantics.
