# Geometry submission and camera preparation

The main forward pass permits uniform-only graph materials to share an
indexed group, including time uniforms, masks and alpha blending. Per-draw
Metal pipelines and depth states determine writes. The backend still
requires producer permission and checks bindings, aliases and attachments.
Submission order remains unchanged. No draw, shader or effect was removed.

The companion local SAGA change admits the next list on the same Metal
queue after commit. Counter lists retain their completion boundary.
Outstanding batches force staged GPU uploads. Retirement still gates
resource release and readback. The 32nd batch waits for completion
before admitting another to bound normal queue depth. A window copy can
queue behind preceding work. The next submission waits for that copy and
surface release, preserving a single pending presentation.

The directional shadow PCF filter computes four clamped texel indices per
axis once. Each row reads four depths and compares before weighting.
Sample count, comparison direction, cascade clamps, accumulation order
and normalization are unchanged. PCSS keeps its existing footprint.

SceneView uses the ECS camera query for target selection and capture.
The existing Camera.isActive filter is preserved. The query runs
against current archetypes each time, so navigation and activation are
visible immediately. Audio cleanup still enumerates all entities.

For a local build set ADAENGINE_SAGA_PACKAGE_PATH to the sibling SAGA
checkout. Updating the remote dependency pin requires a published SAGA
revision. No public game setting or content format changes.
