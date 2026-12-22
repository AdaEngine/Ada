# Release distribution constraints

The v1.1.0 assets use different names on Linux and macOS. Historical Mac ZIPs omit CPU names. Resolve by tag first and inspect the executable. Verify identity and distribution channel on macOS, with signed internal framework links preserved. The Linux launch script also handles the PATH entry point.

A shell-only solution would depend on optional JSON utilities and platform-specific archive handling. A linked Swift Linux executable would require the runtime on a clean host. Go is already used by Studio extension tests. Only builders need Go. Use a pinned system-call module to obtain native exclusive rename on both platforms.
