# Bug assessment — Studio contributor recovery workflow

- **Source**: Main CI run 51104981514
- **Verdict**: valid
- **Result**: in-contract

The contributor job builds Studio, but stops its strict Editor analysis
at 30 minutes and has no runtime recipe for the project-recovery change.
Give the Editor analyzer its own time budget and run the existing
project-recovery action tests for matching changes. Keep build and test
timeouts and all analysis rules. Allow the same job enough overall
time to run its existing engine, GPU and platform profiles together.
