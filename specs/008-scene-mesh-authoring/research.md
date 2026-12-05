# Research — Scene Mesh Authoring

- `Model3DSource` already persists a model reference, survives native scene export, and instantiates from the editor scene loader and runtime model plugin. Adding optional authored settings uses those existing paths.
- `Mesh3DInstancesComponent` provides common draw batching. Terrain has a static model flattener and batch builder, and its brush and palette explicitly require a terrain source. Reuse shared model preparation while giving the new viewport tool scene/grid placement and ordinary scene history.
- `StaticTriangleMesh3DSource` welds shared vertices and prepares static geometry with an explicit world transform. Reuse that collision path and keep generated bodies tied to the authored model's lifetime.
- `EditorMeshPicking` can intersect individual triangles. Surface placement can use its geometry without inheriting material-specific decal selection rules.
- GLB remains the source model, `.ascn` remains the level, and the existing Scene Instance supplies nested reuse. The approved workflow adds no second level format.
