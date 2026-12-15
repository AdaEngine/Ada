# Ranked Store search contract

- Add `POST /v1/store/search/v1` with a bounded JSON object. `query` is required. Optional keys are `category`, `role`, `style`, `format`, `license`, `verifiedTarget` and `limit`. The Store applies strict eligibility, stable ordering and a hard result cap. Invalid filters return 400. An empty successful search returns an empty `items` array.
- Success includes `items` with the public listing fields, search metadata/provenance and compatibility evidence summarized by target, plus `semanticParticipated`. No response includes package keys or reusable vectors. Existing public details remain additive.
- Keep existing browse and details endpoints. Only a genuine unavailable version should trigger legacy search. Use explicit unknown compatibility and fail closed for filters legacy does not support. Preserve transient Store errors as errors.
- Version the hosted catalog addition. Keep legacy definitions and routes compatible. The MCP search accepts the ranked role arguments and legacy browse/sort arguments through the appropriate paths. Search and details are read-only.
- Query mode controls for the comparative study belong in disposable test configuration, with the same public request for each mode.
