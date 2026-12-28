# Implementation Decisions

- Use a project asset at a well-known path. Studio can discover and edit it, and resource loaders and project exporters already carry assets through to the game. Existing projects without the asset use the implicit Master bus.
- Use the miniaudio graph for routing, filtering and measurement. Native audio, web playback and offline movie rendering already consume the same engine graph. Use stable bus identifiers for references and keep the Master endpoint coherent as the authored configuration changes.
- Keep shader source and graph sessions and the Terrain document workflow in place. The dock chooses which tool body is shown. Using a second instance of either editor would split draft state and history.
- Connect the agent to validated editor operations with explicit project targets. The existing scene MCP service provides revision checks and document access. Frontend gestures and filesystem shortcuts would bypass some of those guarantees.
