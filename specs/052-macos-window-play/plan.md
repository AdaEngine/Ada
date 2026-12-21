# Implementation Plan

Use one Window Play command path for desktop hosts with process support.
Keep the existing process wrapper on Windows and use Foundation Process on
macOS with three private pipes, exit notification, and SIGPIPE protection.
The parent validates the project and owns one session. The child validates
the native run destination and owns the runtime, window and Metal resources.
Route commands and responses by session marker and request UUID. Preserve
Windows-only tracked scenes and the other platforms' existing guards.

Exercise the real pipe and process before and after the change. Verify
a staged Release application with Medival, including capture and Stop.
Update StudioDebugging and check AdaEngine.md navigation. Review the diff
independently. The 60 FPS goal uses rendered game frames at native resolution.
