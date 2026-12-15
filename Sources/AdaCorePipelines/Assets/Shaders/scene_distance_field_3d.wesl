// Composes the camera-following distance field of one level from per-mesh distance fields.
// One dispatch writes either whole bricks (8x8x8 voxels) from their instance lists, or clears the volume.
// `volume` holds the distance to the geometry that blocks light, `lightOnlyVolume` the distance to the geometry that
// lights its neighbours without blocking light.

struct Compose {
    // x: voxel size, y: far distance, z: clear all (1) or only the additional channel (2),
    // w: the additional light-only volume has storage.
    level: vec4f,
}

struct Brick {
    // xyz: brick position inside the wrapping volume, w: first entry in the instance list.
    storage: vec4i,
    // xyz: brick position in world space, in bricks of this level; w: number of entries.
    coordinate: vec4i,
}

struct Instance {
    worldToLocal: mat4x4f,
    // xyz: field resolution, w: first sample in the shared data.
    resolution: vec4u,
    // xyz: lower corner of the field in local space, w: local voxel size.
    minimum: vec4f,
    // x: distance of the largest sample, y: smallest axis scale of the instance.
    range: vec4f,
    // The surface data of the instance, read by `surface_cache_material_3d.wesl`.
    surface: vec4u,
    surfaceMinimum: vec4f,
    // x: 1 when the instance lights its neighbours, y: 1 when it blocks light.
    flags: vec4f,
}

@group(0) @binding(0) var volume: texture_storage_3d<r32float, write>;
@group(0) @binding(1) var<storage, read> bricks: array<Brick>;
@group(0) @binding(2) var<storage, read> brickInstances: array<u32>;
@group(0) @binding(3) var<storage, read> instances: array<Instance>;
@group(0) @binding(4) var<storage, read> samples: array<u32>;
@group(0) @binding(5) var<uniform> compose: Compose;
@group(0) @binding(6) var lightOnlyVolume: texture_storage_3d<r32float, write>;

// Two normalized 16-bit samples share one word.
fn fieldSample(instance: Instance, cell: vec3u) -> f32 {
    let index = instance.resolution.w + cell.x + instance.resolution.x * (cell.y + instance.resolution.y * cell.z);
    let word = samples[index / 2u];
    let value = bitcast<i32>(word << (16u - 16u * (index & 1u))) >> 16u;
    return f32(value) / 32767.0 * instance.range.x;
}

// Trilinear local distance; outside the grid the distance to the grid is added.
fn fieldDistance(instance: Instance, point: vec3f) -> f32 {
    let minimum = instance.minimum.xyz;
    let voxel = instance.minimum.w;
    let maximum = minimum + vec3f(instance.resolution.xyz) * voxel;
    let inside = clamp(point, minimum, maximum);
    let last = vec3f(instance.resolution.xyz) - vec3f(1.0);
    let grid = clamp((inside - minimum) / voxel - vec3f(0.5), vec3f(0.0), last);
    let first = vec3u(grid);
    let second = min(first + vec3u(1u), instance.resolution.xyz - vec3u(1u));
    let t = grid - vec3f(first);
    let near = mix(
        mix(fieldSample(instance, first), fieldSample(instance, vec3u(second.x, first.y, first.z)), t.x),
        mix(fieldSample(instance, vec3u(first.x, second.y, first.z)), fieldSample(instance, vec3u(second.x, second.y, first.z)), t.x),
        t.y
    );
    let far = mix(
        mix(fieldSample(instance, vec3u(first.x, first.y, second.z)), fieldSample(instance, vec3u(second.x, first.y, second.z)), t.x),
        mix(fieldSample(instance, vec3u(first.x, second.y, second.z)), fieldSample(instance, second), t.x),
        t.y
    );
    return mix(near, far, t.z) + length(point - inside);
}

@compute @workgroup_size(4, 4, 4)
fn scene_distance_field(
    @builtin(workgroup_id) group: vec3u,
    @builtin(local_invocation_id) local: vec3u
) {
    let voxel = compose.level.x;
    let far = compose.level.y;
    if compose.level.z > 0.5 {
        if compose.level.z < 1.5 {
            textureStore(volume, vec3i(group * 4u + local), vec4f(far, 0.0, 0.0, 0.0));
        }
        if compose.level.w > 0.5 {
            textureStore(lightOnlyVolume, vec3i(group * 4u + local), vec4f(far, 0.0, 0.0, 0.0));
        }
        return;
    }
    // group.x selects one of the eight 4x4x4 parts of a brick, group.y the brick.
    let part = vec3u(group.x & 1u, (group.x >> 1u) & 1u, (group.x >> 2u) & 1u);
    let cell = part * 4u + local;
    let brick = bricks[group.y];
    let position = (vec3f(brick.coordinate.xyz * 8 + vec3i(cell)) + vec3f(0.5)) * voxel;
    var blocking = far;
    var lighting = far;
    let first = u32(brick.storage.w);
    for (var i = 0u; i < u32(brick.coordinate.w); i += 1u) {
        let instance = instances[brickInstances[first + i]];
        let point = (instance.worldToLocal * vec4f(position, 1.0)).xyz;
        // Surfaces thinner than the mesh field are thickened, by at most half a voxel of this level.
        let thickening = min(0.5 * instance.minimum.w * instance.range.y, 0.5 * voxel);
        let distance = fieldDistance(instance, point) * instance.range.y - thickening;
        if instance.flags.y > 0.5 {
            blocking = min(blocking, distance);
        } else if instance.flags.x > 0.5 {
            lighting = min(lighting, distance);
        }
    }
    let texel = vec3i(brick.storage.xyz * 8 + vec3i(cell));
    textureStore(volume, texel, vec4f(blocking, 0.0, 0.0, 0.0));
    if compose.level.w > 0.5 {
        textureStore(lightOnlyVolume, texel, vec4f(lighting, 0.0, 0.0, 0.0));
    }
}
