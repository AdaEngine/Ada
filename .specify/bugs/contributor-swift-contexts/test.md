# Tests — missing Swift build contexts in contributor validation

- **Result**: verified

The contributor profile test failed before the macOS build and test commands
received the optional-target flag, then passed with the flag enabled and
the strict analyzer still scheduled. SwiftPM's actual dump of both graphs
confirmed that the flag adds the command plugin target and the guarded
Linux test target with an X11 dependency limited to Linux. The normal
native graph and the gated browser plugin product remain unchanged.

The macOS build sees the guarded Linux source. Its window lifecycle runs
under X11 and Wayland on Linux, where the guarded code is active.
