# Native analyzer availability

The publication planner checks the native compiler-log reader with an isolated Swift compile. Only an explicit zero-file success from the probe means the reader is unavailable. An error, ambiguous result, or absent CI mapping keeps the local check. The complete validation path still requires actual coverage. The existing macOS job also runs the iPad simulator for shared UI changes. The Darwin test now uses a Darwin compiler path and compares parsed, canonical file names.
