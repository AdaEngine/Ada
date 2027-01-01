# Language values

| Field | Contract |
| --- | --- |
| `Version.components` | One to three unsigned decimal components. Normalize absent components to zero and compare lexicographically. Reject overflow and extra separators. |
| `Context.configuration` | Exactly Debug or Release. Build operation overrides project configuration. A public transfer selects Release. |
| `Context.flags` | Unique case-sensitive ASCII identifiers. Reserve DEBUG, RELEASE, os and available. An absent set is empty. |
| `Context.platform` | Destination for compilation, executing OS for runtime. Preserve an unresolved platform only while preparing a portable transfer. |
| `Context.versions` | Optional deployment floor or running OS version, independent engine version and optional Studio tool version. Unknown means unavailable for the matching subject. |
| `Context.role` | Game by default. Only a Studio tool, command, generator or service script host can supply Studio availability. |
| `Selection.sources` | Canonical source paths, active text and original positions. Selection precedes module graph construction. Inactive text never enters the targeted output. |
| `Callable.requirements` | At most one threshold per subject, combined by conjunction on a function or method. A callable may also have one deprecation with optional nonempty message and replacement. |
| `Finding.location` | Path, line and UTF-16 column of the original use or declaration. Diagnostics carry a severity and message. |

A changed source or context produces a new candidate. Only validated candidates can replace the current generation. A different generated layout requires rebuilding. Never update pinned files or authored buffers during selection.
