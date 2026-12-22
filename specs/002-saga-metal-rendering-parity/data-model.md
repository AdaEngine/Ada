# Runtime data model

- Temporal camera state owns a scaler and history for a source camera, method, and pair of dimensions. Discontinuities reset the history. Camera configuration retains its existing default decoding.
- A spatial scaler is keyed by input and output dimensions and formats. Native calls access SAGA-owned textures with declared read or write access.
- Render ray-query capability distinguishes shader stage support. A GPU scene binds a top-level acceleration structure, whose bottom-level resources live through submission retirement.
