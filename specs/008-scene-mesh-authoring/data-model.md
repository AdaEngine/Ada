# Data Model — Scene Mesh Authoring

- An authored Model 3D has a portable source and optional settings for an instance group or static collision.
- An instance group owns stable local placement IDs and local transforms. An empty group is valid. All placements share imported materials. Individual model objects use the existing entity transform.
- A static collision setting belongs to an individual model. The modes are none, box with explicit dimensions, and triangle geometry from the selected static GLB.
- Runtime draw batches and colliders derive from authored data. They are regenerated when resource content or a relevant transform changes and stay outside scene serialization.
