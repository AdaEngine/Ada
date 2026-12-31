# Windows frame scheduling verification

- **Result**: verified

The opt-in Windows timing regression in WindowGroupFramePacingTests schedules 31 one-millisecond wakes against a monotonic deadline. It has a bounded timeout. Use ADAENGINE_WINDOWS_FRAME_TIMING=1 on a quiet Windows test host with high-resolution waitable timers. With the original dispatch wake the first reproduction recorded a median 15.83 ms and failed the 8 ms bound. The high-resolution implementation passed the same test. The timer test is opt-in because it measures OS scheduling.

The Windows Swift 6.3.1 Release Player reproduced stalls at 20 actors with only the script and HUD improvements. Two successive runs averaged 26.85 FPS. Reversing the order against the previous Player gave 27.55 FPS. Traces included a 368 ms interval outside the update after a 15.44 ms update. After rebuilding AdaPlatform with the new timer the two runs reached 58.2 and 58.4 FPS with a minimum 57.8 FPS measurement window. The full map reached 57.6 and 58.3 FPS. The runs used the same player protocol and unchanged scenario.

These checks verify the local reproduction. Complete platform validation through the contribution workflow remains outstanding.
