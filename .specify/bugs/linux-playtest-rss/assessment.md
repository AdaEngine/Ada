# Bug assessment — Linux playtest resident memory

- **Source**: Main CI run 51104981554 (2fc3c3521)
- **Verdict**: valid
- **Result**: in-contract

The Ubuntu native Studio job fails before its integration tests. Swift resolves
the Linux field parser in `EditorPlaytestProcessMemory.residentBytes` to an
incompatible `UInt64.init` overload. The Linux code reads the second field of
`/proc/self/statm` as a decimal page count and converts it to bytes.

Use an explicit conversion of the selected field, preserving the existing
nil result when the field is absent or invalid. Compile and run the actual
Linux function body against `/proc/self/statm` with Swift 6.3.2. The public
metrics and guide do not change.
