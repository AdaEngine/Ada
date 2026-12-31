# AdaScript splits a single print into several runtime log entries

- **Result**: in-contract

The Windows contributor suite failed at AdaScriptStandardLibraryTests.swift
in functionsExecute. Running that suite separately also failed. In a separate
diagnostic build of the test from main, the log contained "AdaScript" and
" standard library" as distinct entries. The test expects one entry for the
whole call. The same source on main and the Voice Mode branch loops over
the arguments and issues one native System.put per argument.

Join each call's arguments with Gravity's existing string conversion and pass
one string to the corresponding native function. Keep newline behavior,
the native UTF-8 limit and Community's output restrictions. Check multi-value
print and put, including mixed types, no arguments and the existing UTF-8 case.
