# Tests — SwiftLint toolchain selection from compiler logs

- **Result**: verified

The regression fixture reproduces mixed clang and SwiftPM output and
checks the selected toolchain. The corrected selector chose Swift 6.3.2
from the actual engine and Editor compiler logs.

SwiftLint initially skipped `AdaWebExportPlugin.swift` despite SwiftPM
having compiled it. The standalone SwiftLint run analyzed that exact
source successfully after its driver command included the module name
that Swift's frontend reported.
