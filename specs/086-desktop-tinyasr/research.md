# Integration decisions

- Use the existing store because it verifies Ed25519 signatures, hashes, host identity and active releases. The animation job format requires an AdaScript panel, rig and clip, so give speech its own validation branch and wire contract.
- Compile the worker against the upstream Rust session API and reuse the C binding's JSON encoder to avoid a second event serializer. Its single-language session and streaming event types match local preview and finish. One shared en-ru-uk pack and Silero VAD fit the archive budget. Pin compatible source, licenses and data at build time.
- Use bounded pipes and the existing audio ring. A temporary recording would violate FR-005. Neither desktop supports Apple authorization preflight. Open the device only after explicit activation and recognition readiness.
- Apply the final text through the current session draft mechanism, including selection and undo. Mutable partial text in the saved prompt would trigger autocomplete and stale writes.
