// Fills the albedo and emission volumes of one level of the surface cache.
// A voxel holds a surface when it lies within a voxel and a half of the stored scene distance; its colour comes
// from the surface data of the nearest mesh. One dispatch writes either whole bricks or clears the volumes.
// The alpha of the albedo is zero for no surface, one for a surface that blocks light and LIGHT_ONLY_ALPHA for one
// that only lights its neighbours.

const LIGHT_ONLY_ALPHA: f32 = 0.75;

struct Compose {
    // x: voxel size of the level, y: 1 to clear the volumes.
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
    // xyz: surface data resolution, w: first word in the surface data; x is zero without surface data.
    surface: vec4u,
    // xyz: lower corner of the surface data in local space, w: its voxel size.
    surfaceMinimum: vec4f,
    // x: 1 when the instance lights its surroundings.
    flags: vec4f,
}

@group(0) @binding(0) var albedoVolume: texture_storage_3d<rgba8unorm, write>;
@group(0) @binding(1) var emissionVolume: texture_storage_3d<rgba8unorm, write>;
@group(0) @binding(2) var<storage, read> bricks: array<Brick>;
@group(0) @binding(3) var<storage, read> brickInstances: array<u32>;
@group(0) @binding(4) var<storage, read> instances: array<Instance>;
@group(0) @binding(5) var<storage, read> samples: array<u32>;
@group(0) @binding(6) var<storage, read> surfaces: array<u32>;
@group(0) @binding(7) var<uniform> compose: Compose;
@group(0) @binding(8) var sceneField: texture_3d<f32>;
@group(0) @binding(9) var lightOnlyField: texture_3d<f32>;

// Two normalized 16-bit samples share one word.
fn fieldSample(instance: Instance, cell: vec3u) -> f32 {
    let index = instance.resolution.w + cell.x + instance.resolution.x * (cell.y + instance.resolution.y * cell.z);
    let word = samples[index / 2u];
    let value = bitcast<i32>(word << (16u - 16u * (index & 1u))) >> 16u;
    return f32(value) / 32767.0 * instance.range.x;
}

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
fn surface_cache_material(
    @builtin(workgroup_id) group: vec3u,
    @builtin(local_invocation_id) local: vec3u
) {
    if compose.level.y > 0.5 {
        let texel = vec3i(group * 4u + local);
        textureStore(albedoVolume, texel, vec4f(0.0));
        textureStore(emissionVolume, texel, vec4f(0.0));
        return;
    }
    let voxel = compose.level.x;
    let part = vec3u(group.x & 1u, (group.x >> 1u) & 1u, (group.x >> 2u) & 1u);
    let cell = part * 4u + local;
    let brick = bricks[group.y];
    let texel = brick.storage.xyz * 8 + vec3i(cell);
    let position = (vec3f(brick.coordinate.xyz * 8 + vec3i(cell)) + vec3f(0.5)) * voxel;
    // Surfaces of either channel: geometry that blocks light, and geometry that only lights its neighbours.
    let stored = min(textureLoad(sceneField, texel, 0).x, textureLoad(lightOnlyField, texel, 0).x);
    var albedo = vec4f(0.0);
    var emission = vec4f(0.0);
    if stored >= -0.5 * voxel && stored < 1.5 * voxel {
        // The nearest placement decides which surface the voxel shows.
        var best = 1.0e9;
        var chosen = -1;
        let first = u32(brick.storage.w);
        for (var i = 0u; i < u32(brick.coordinate.w); i += 1u) {
            let instance = instances[brickInstances[first + i]];
            let point = (instance.worldToLocal * vec4f(position, 1.0)).xyz;
            let distance = fieldDistance(instance, point) * instance.range.y;
            if distance < best {
                best = distance;
                chosen = i32(i);
            }
        }
        if chosen >= 0 {
            let instance = instances[brickInstances[first + u32(chosen)]];
            // Without surface data (still being built, failed or over its budget) the mesh blocks light and receives
            // it in the image, but holds nothing in the cache and so lights none of its neighbours.
            if instance.flags.x > 0.5 && instance.surface.x != 0u {
                let point = (instance.worldToLocal * vec4f(position, 1.0)).xyz;
                let size = vec3i(instance.surface.xyz);
                let cellAt = vec3i(floor((point - instance.surfaceMinimum.xyz) / instance.surfaceMinimum.w));
                let at = clamp(cellAt, vec3i(0), size - vec3i(1));
                let index = u32(at.x + size.x * (at.y + size.y * at.z));
                let count = u32(size.x * size.y * size.z);
                // Alpha one marks a surface that blocks light, LIGHT_ONLY_ALPHA one that only lights its neighbours,
                // so that the cache treats the voxel as the placement that coloured it.
                let kind = select(LIGHT_ONLY_ALPHA, 1.0, instance.flags.y > 0.5);
                albedo = vec4f(unpack4x8unorm(surfaces[instance.surface.w + index]).rgb, kind);
                emission = unpack4x8unorm(surfaces[instance.surface.w + count + index]);
            }
        }
    }
    textureStore(albedoVolume, texel, albedo);
    textureStore(emissionVolume, texel, emission);
}
