# Research

- A separate Preview instance gives each scenario fresh runtime state without closing the user's game. The existing Player message origin and source validation stay in effect.
- World snapshots must synchronize with the root app update. Use the native scenario's typed reflection and runtime component descriptors. The edit-mode entity bridge tracks authored entities and is separate from Play sampling.
- The browser's present scheduling and simulation stepping are separate. Fixed scenarios must acknowledge the world update before state inspection. Real mouse and touch event fixtures must exercise normal game routing.
- A negotiated catalog keeps old hosted contracts compatible. Existing legacy mode filtering and action permissions still govern discovery.
- TestWorld's synchronous scheduler wait cannot run on WASI. Use cooperative browser execution for the existing test language and isolated browser execution for cancellation. Preserve source, filter, assertion and runtime semantics of the native runner.
