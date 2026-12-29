# Standalone Steamworks data model

| Entity | Owner | Data |
| --- | --- | --- |
| Extension manifest | Steamworks repository | Version 1.0.0, runtime version, imported API, integer App ID and SDK relative dependency |
| Project selection | Ada generic host | Package ID, validated portable settings and enabled state |
| Local approval and source selection | Ada generic host | Machine-local resolved source and approved package fingerprint |
| Game session | Steamworks adapter | App ID, Steam client state, requested achievements and callback outcomes |
