# Steamworks data model

- **Addon manifest.** A fixed Steamworks ID, schema version, and semantic release
  version. ZIP instructions and example are inert and may never register code.
- **Installation receipt.** Per-project Steamworks version and optional Store
  provenance. Only a fully validated addon replaces a receipt.
- **Project Steamworks settings.** Explicit opt-in and nonzero unsigned 32-bit App ID.
  Missing values decode with Steamworks disabled. The developer's chosen SDK path
  lives in local preferences indexed by project.
- **Game Steamworks session.** The resolved App ID, available/unavailable status,
  and achievement states keyed by Steam's published achievement API name. Each
  request reaches a terminal state from Steam's result, timeout, or session shutdown.
- **Windows export.** A clean project snapshot and fixed game descriptor. An enabled
  export includes a validated x64 Steam redistributable beside the game executable.
