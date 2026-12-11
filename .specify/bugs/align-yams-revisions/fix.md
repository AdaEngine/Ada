# Align Yams in the Studio package graph

Studio now selects the pinned AdaMCP dependency by default. Local AdaMCP development is still available through `ADA_MCP_LOCAL_PATH`. The pinned AdaMCP and the engine already use the same Yams revision. The Studio manifest also honors `ADAENGINE_YAMS_PACKAGE_PATH` alongside the engine and StudioCore manifests.

The lockfile records the default AdaMCP and SwiftTerm revisions from the Studio manifest. The native developer CLI and standalone macOS launcher stage the pinned AdaMCP when selecting a local engine path. The Cloud AI guide explains how to supply local package overrides.
