# Data model

## LightingMethod

| Field | Rules |
| --- | --- |
| `LightingMethod.camera` | `projectDefault` (default and missing value), `off`, `dynamic` |
| `LightingMethod.project` | `off` (default), `dynamic` |
| `LightingMethod.debugView` | `none` (default), `distanceField`, `skyVisibility` |

Resolution: path tracing enabled wins; then the camera value; `projectDefault` takes the project value.
An unknown stored value decodes to the default.

## Occluder

| Field | Rules |
| --- | --- |
| `Occluder.isOccluder` | Default true; resolved from the entity or its nearest ancestor |

## MeshDistanceField

| Field | Rules |
| --- | --- |
| `MeshDistanceField.version` | Exactly the current builder version |
| `MeshDistanceField.resolution` | 4 to 64 per axis |
| `MeshDistanceField.voxelSize` | Finite and positive |
| `MeshDistanceField.bounds` | Finite, minimum below maximum |
| `MeshDistanceField.range` | Finite and positive; scales the normalized samples |
| `MeshDistanceField.samples` | Count equals the product of the resolution |
| `MeshDistanceField.key` | 128-bit content digest |
| `MeshDistanceField.fileSize` | At most 4 MiB and equal to header plus samples |
| `MeshDistanceField.sourceTriangles` | At most 1,000,000; larger meshes are excluded with a reason |

A file that breaks any rule is rejected with a reason and rebuilt. Paths stay inside the cache directory.

State: `pending` to `ready`, or `pending` to `excluded(reason)`. A geometry change creates a new key.

## SceneDistanceField (per view)

| Field | Rules |
| --- | --- |
| `SceneDistanceField.levels` | 4 |
| `SceneDistanceField.resolution` | 128 per axis |
| `SceneDistanceField.voxelSize` | 0.1 m doubled per level |
| `SceneDistanceField.brickUpdates` | At most 512 per frame |
| `SceneDistanceField.instances` | At most 16,384; farthest dropped first and counted |
| `SceneDistanceField.meshDataBytes` | At most 64 MiB, shared by views |

Released when the view is destroyed, resized for screen resources, or the method stops being active.

## LightingStatus (per view)

| Field | Rules |
| --- | --- |
| `LightingStatus.requested` | The camera value |
| `LightingStatus.active` | `off` or `dynamic` |
| `LightingStatus.fallbackReason` | Readable text, present only when dynamic was requested and is inactive |
| `LightingStatus.meshCounts` | Represented, pending, excluded |
| `LightingStatus.droppedInstances` | Count over the budget |
| `LightingStatus.memoryBytes` | GPU bytes held for the view, including the shared mesh data |
| `LightingStatus.updatedBricks` | Bricks encoded in the last frame |

GPU time is reported through `Render3DPerformanceMetrics` under `globalIllumination`. The name `dynamicGI`
already belongs to irradiance probes.
