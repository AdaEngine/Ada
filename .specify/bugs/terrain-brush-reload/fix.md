# Terrain source brush recovery

- **Slug**: terrain-brush-reload
- **Assessment**: ./assessment.md
- **Result**: applied

The local Storm Pass project in .build-tools/dock063/Project also renders its own landscape. In Sources/StormPass/{ValleyEdits,LiveScene,StormRender,Moss}.swift, compare the active checkpoint's file dates with the loaded version. Ignore unrelated history files. On placement changes with identical elevation, reuse the fixed shoreline and replace the changed model draws while reusing landscape resources and scheduling painted patches. Tests/StormPassTests/CheckpointTests.swift covers poll ordering. Backups of these Swift sources are next to the project (*.pre-fast). The scene file was not modified.

Source palette refresh uses the authored resource and validates asynchronous results. A ready heightfield can adopt a verified private sibling using a copy-on-write storage snapshot and a cache rooted at that sibling. The first live batch is submitted at the checkpoint. Subsequent publication reads the surface and acknowledges the edit together. An unchanged dab can restore the original without another cold load. A heightfield ring samples its 48 distinct XZ positions directly. Volumes and triangle surfaces retain closest-surface queries.

The optional TerrainInstancePreview bridge delivers changed cells before the private checkpoint is saved. The local Storm Pass package now explicitly depends on AdaScene. Its renderer shows an immediate shell for painted cushions, then fills in detail in batches of four. It retains committed resources during erases, withdraws a cancelled stroke and drops pending data on document decode failure. This optimization targets the four migrated preview specimens. Ordinary project meshes keep the existing authoring and document path.

Terrain3DHeightEditStatus.applied may precede the end of geometry preparation. Validate readiness and the same storage/revision in the world access that enqueues Terrain3DSave. Otherwise the source save system can return busy and the editor must withdraw the just-published stroke.
