# Fix — SwiftLint toolchain selection from compiler logs

Determine the build toolchain from the executable at the start of real
compiler invocations. When a SwiftPM plugin driver omits its module name,
give SwiftLint a copy of that command with the module name from the build
log made explicit. Retain the original log and the requirement that every
changed file be analyzed.

Remove three unused render imports reported after the analysis reached
the platform window sources.
