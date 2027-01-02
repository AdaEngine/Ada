# Authoring Contract

The native tool surfaces share the owning project, scene and asset operations. An agent first inspects the explicit target, then applies validated changes and inspects the resulting revision or diagnostics. Tool discovery advertises supported actions with their input shape. The same result is visible in Studio and can be reverted through the owning history.

- Audio inspection returns the mixer and the target Audio Source settings. Audio edits change the mixer, selected source, effect or snapshot. The operation returns updated state, validation errors or current output availability.
- Shader inspection returns source or graph identity, supported parameters and compilation state. Shader edits use the owning preview/save or bake workflow, preserve last usable output on validation failures and disclose unresolved document or dependency revisions.
- Terrain inspection returns the scene target, backend and modes. Terrain edits specify parameters, affected area, target and seed where applicable. Invalid targets and incompatible operations preserve the current committed terrain.
