# Playground release contract drift

The merge of PR #310 left the generated WebUI agent snapshot out of sync with its native sources. On `4fba6efff`, the exporter detects 22 changed source fingerprints and 3 newly tracked sources. WebUI tests that load the actual snapshot fail. The same merge introduced two identical SwiftTerm pins in `Editor/Package.resolved`. SwiftPM rejected the lockfile in the Ubuntu signed-worker job.

The existing release contract requires the WebUI snapshot to come from the matching Ada Studio executable, and SwiftPM requires one pin per package identity. Repair these generated files without changing the engine APIs. Cloud tool catalog versions are independently pinned in Ada Cloud.

The Windows Editor suite reproduced a layout-scope regression on the merged sources. Selecting another entity kept the controls mounted and left their frame unchanged, but selectionKeepsReusedControlEnvironment failed because the workbench installed a new Performance callback in the environment during its update. The callback identity is not layout data.
