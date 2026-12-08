// Refreshes the outgoing radiance of the surface voxels of the bricks of one level: direct light from the sun
// and the local lights, blocked by the scene field, the emission of the surface, and the light that the other
// cached surfaces send back. The result goes to a buffer, so that no voxel reads what another one writes.

const LEVELS: i32 = 4;
const RESOLUTION: i32 = 128;
const STEPS: i32 = 48;
const RANGE: f32 = 20.0;
const RAYS: i32 = 6;
const PI: f32 = 3.14159265;
const GOLDEN_ANGLE: f32 = 2.39996323;
// Light that one sample brings back is bounded, so that a bright emitter does not leave fireflies.
const SAMPLE_LIMIT: f32 = 16.0;
const EMISSION_SCALE: f32 = 16.0;
// The share of a refresh in a region whose light changed, so that light that left it fades in a few refreshes.
const CHANGED_WEIGHT: f32 = 0.5;

struct Params {
    // xyz: first voxel covered by the level; w: voxel size.
    levels: array<vec4f, 4>,
    // x: level, y: frame, z: share of the new result in the stored radiance, w: first slot of the level in the results.
    cache: vec4f,
    // x: 1 when the field holds geometry that lights its neighbours without blocking light.
    field: vec4f,
}

struct Brick {
    // xyz: the brick in the wrapping volume, w: level.
    storage: vec4i,
    // xyz: the brick in world space, w: 1 when the stored radiance belongs to another place, 2 when the light changed.
    coordinate: vec4i,
}

@group(0) @binding(0) var albedoVolume: texture_3d<f32>;
@group(0) @binding(1) var emissionVolume: texture_3d<f32>;
@group(0) @binding(2) var sceneField0: texture_3d<f32>;
@group(0) @binding(3) var sceneField1: texture_3d<f32>;
@group(0) @binding(4) var sceneField2: texture_3d<f32>;
@group(0) @binding(5) var sceneField3: texture_3d<f32>;
@group(0) @binding(6) var radiance0: texture_3d<f32>;
@group(0) @binding(7) var radiance1: texture_3d<f32>;
@group(0) @binding(8) var radiance2: texture_3d<f32>;
@group(0) @binding(9) var radiance3: texture_3d<f32>;
@group(0) @binding(10) var<storage, read_write> results: array<vec4f>;
@group(0) @binding(11) var<storage, read> bricks: array<Brick>;
@group(0) @binding(12) var<storage, read> lights: array<vec4f>;
@group(0) @binding(13) var<uniform> params: Params;
@group(0) @binding(14) var fieldSampler: sampler;
@group(0) @binding(15) var lightOnly0: texture_3d<f32>;
@group(0) @binding(16) var lightOnly1: texture_3d<f32>;
@group(0) @binding(17) var lightOnly2: texture_3d<f32>;
@group(0) @binding(18) var lightOnly3: texture_3d<f32>;

// Offsets into the light array.
const DIRECTIONS: u32 = 1u;
const DIRECTIONAL_RADIANCE: u32 = 5u;
const POSITIONS: u32 = 9u;
const LOCAL_RADIANCE: u32 = 17u;
const SPOT_DIRECTIONS: u32 = 25u;
const SPOT_INNER: u32 = 33u;

fn levelAt(position: vec3f) -> i32 {
    for (var level = 0; level < LEVELS; level += 1) {
        let window = params.levels[level];
        let grid = position / window.w - window.xyz;
        if all(grid >= vec3f(1.0)) && all(grid < vec3f(f32(RESOLUTION) - 1.0)) {
            return level;
        }
    }
    return -1;
}

// x: distance to the geometry that blocks light, y: distance to the geometry that lights its neighbours without
// blocking light, read only when the field holds such geometry.
fn sceneDistances(level: i32, position: vec3f) -> vec2f {
    let uvw = position / (params.levels[level].w * f32(RESOLUTION));
    var distances = vec2f(0.0, 1.0e9);
    switch level {
        case 0: { distances.x = textureSampleLevel(sceneField0, fieldSampler, uvw, 0.0).x; }
        case 1: { distances.x = textureSampleLevel(sceneField1, fieldSampler, uvw, 0.0).x; }
        case 2: { distances.x = textureSampleLevel(sceneField2, fieldSampler, uvw, 0.0).x; }
        default: { distances.x = textureSampleLevel(sceneField3, fieldSampler, uvw, 0.0).x; }
    }
    if params.field.x > 0.5 {
        switch level {
            case 0: { distances.y = textureSampleLevel(lightOnly0, fieldSampler, uvw, 0.0).x; }
            case 1: { distances.y = textureSampleLevel(lightOnly1, fieldSampler, uvw, 0.0).x; }
            case 2: { distances.y = textureSampleLevel(lightOnly2, fieldSampler, uvw, 0.0).x; }
            default: { distances.y = textureSampleLevel(lightOnly3, fieldSampler, uvw, 0.0).x; }
        }
    }
    return distances;
}

// The distance to any cached surface, whether it blocks light or only lights its neighbours.
fn sceneDistance(level: i32, position: vec3f) -> f32 {
    let distances = sceneDistances(level, position);
    return min(distances.x, distances.y);
}

// The distance to the geometry that blocks light.
fn blockingDistance(level: i32, position: vec3f) -> f32 {
    let uvw = position / (params.levels[level].w * f32(RESOLUTION));
    switch level {
        case 0: { return textureSampleLevel(sceneField0, fieldSampler, uvw, 0.0).x; }
        case 1: { return textureSampleLevel(sceneField1, fieldSampler, uvw, 0.0).x; }
        case 2: { return textureSampleLevel(sceneField2, fieldSampler, uvw, 0.0).x; }
        default: { return textureSampleLevel(sceneField3, fieldSampler, uvw, 0.0).x; }
    }
}

// The radiance the cached surfaces send out around a position. The alpha channel is the coverage of surfaces,
// so that empty voxels around a surface do not darken it.
fn cachedRadiance(position: vec3f) -> vec3f {
    let level = levelAt(position);
    if level < 0 {
        return vec3f(0.0);
    }
    let uvw = position / (params.levels[level].w * f32(RESOLUTION));
    var sampled: vec4f;
    switch level {
        case 0: { sampled = textureSampleLevel(radiance0, fieldSampler, uvw, 0.0); }
        case 1: { sampled = textureSampleLevel(radiance1, fieldSampler, uvw, 0.0); }
        case 2: { sampled = textureSampleLevel(radiance2, fieldSampler, uvw, 0.0); }
        default: { sampled = textureSampleLevel(radiance3, fieldSampler, uvw, 0.0); }
    }
    if sampled.a < 0.05 {
        return vec3f(0.0);
    }
    return min(sampled.rgb / sampled.a, vec3f(SAMPLE_LIMIT));
}

// Whether a ray enters the thickened geometry that blocks light before it reaches the limit.
fn blocked(origin: vec3f, direction: vec3f, startVoxel: f32, limit: f32) -> bool {
    var travelled = startVoxel;
    for (var i = 0; i < STEPS; i += 1) {
        let position = origin + direction * travelled;
        let level = levelAt(position);
        if level < 0 {
            break;
        }
        let voxel = params.levels[level].w;
        let distance = blockingDistance(level, position);
        if distance < 0.5 * voxel {
            return true;
        }
        travelled += max(distance, voxel);
        if travelled > limit {
            break;
        }
    }
    return false;
}

// The light that the cached surfaces along a ray send back: the first one that blocks light ends the ray. The first
// one that only lights its neighbours adds its light and lets the ray go on.
fn gathered(origin: vec3f, direction: vec3f, startVoxel: f32, limit: f32) -> vec3f {
    var travelled = startVoxel;
    var light = vec3f(0.0);
    var passed = false;
    for (var i = 0; i < STEPS; i += 1) {
        let position = origin + direction * travelled;
        let level = levelAt(position);
        if level < 0 {
            break;
        }
        let voxel = params.levels[level].w;
        let distances = sceneDistances(level, position);
        // Look a little out of the surface: the hit lies half a voxel above the thickened one.
        if distances.x < 0.5 * voxel {
            return light + cachedRadiance(position - direction * 0.25 * voxel);
        }
        var step = distances.x;
        if !passed {
            if distances.y < 0.5 * voxel {
                light += cachedRadiance(position - direction * 0.25 * voxel);
                passed = true;
            } else {
                step = min(step, distances.y);
            }
        }
        travelled += max(step, voxel);
        if travelled > limit {
            break;
        }
    }
    return light;
}

fn hash(value: vec3u, seed: u32) -> f32 {
    var h = value.x * 374761393u + value.y * 668265263u + value.z * 2147483647u + seed * 3266489917u;
    h = (h ^ (h >> 13u)) * 1274126177u;
    h = h ^ (h >> 16u);
    return f32(h & 0xFFFFFFu) / 16777216.0;
}

fn storedRadiance(level: i32, texel: vec3i) -> vec4f {
    switch level {
        case 0: { return textureLoad(radiance0, texel, 0); }
        case 1: { return textureLoad(radiance1, texel, 0); }
        case 2: { return textureLoad(radiance2, texel, 0); }
        default: { return textureLoad(radiance3, texel, 0); }
    }
}

@compute @workgroup_size(4, 4, 4)
fn surface_cache_light(
    @builtin(workgroup_id) group: vec3u,
    @builtin(local_invocation_id) local: vec3u
) {
    let level = i32(params.cache.x);
    let voxel = params.levels[level].w;
    let part = vec3u(group.x & 1u, (group.x >> 1u) & 1u, (group.x >> 2u) & 1u);
    let cell = part * 4u + local;
    let brick = bricks[group.y];
    let texel = brick.storage.xyz * 8 + vec3i(cell);
    let slot = u32(params.cache.w) + group.y * 512u + cell.x + 8u * (cell.y + 8u * cell.z);
    let albedo = textureLoad(albedoVolume, texel, 0);
    if albedo.a < 0.5 {
        results[slot] = vec4f(0.0);
        return;
    }
    let world = vec3i(brick.coordinate.xyz * 8 + vec3i(cell));
    let position = (vec3f(world) + vec3f(0.5)) * voxel;
    // The normal follows the scene distance, which grows away from the surface.
    let x = vec3f(voxel, 0.0, 0.0);
    let y = vec3f(0.0, voxel, 0.0);
    let z = vec3f(0.0, 0.0, voxel);
    var normal = vec3f(
        sceneDistance(level, position + x) - sceneDistance(level, position - x),
        sceneDistance(level, position + y) - sceneDistance(level, position - y),
        sceneDistance(level, position + z) - sceneDistance(level, position - z)
    );
    if dot(normal, normal) < 1.0e-10 {
        normal = vec3f(0.0, 1.0, 0.0);
    }
    normal = normalize(normal);
    let distances = sceneDistances(level, position);
    let clearance = min(distances.x, distances.y);
    let origin = position + normal * max(voxel - clearance, 0.25 * voxel);

    var direct = vec3f(0.0);
    let directionalCount = u32(lights[0].x);
    for (var i = 0u; i < directionalCount; i += 1u) {
        let toLight = lights[DIRECTIONS + i].xyz;
        let facing = dot(normal, toLight);
        if facing > 0.0 && !blocked(origin, toLight, voxel, RANGE * 3.0) {
            direct += lights[DIRECTIONAL_RADIANCE + i].rgb * facing / PI;
        }
    }
    let localCount = u32(lights[0].y);
    for (var i = 0u; i < localCount; i += 1u) {
        let light = lights[POSITIONS + i];
        let delta = light.xyz - position;
        let distance = length(delta);
        if distance >= light.w || distance < 1.0e-4 {
            continue;
        }
        let toLight = delta / distance;
        let facing = dot(normal, toLight);
        if facing <= 0.0 {
            continue;
        }
        let ratio = distance / light.w;
        let cutoff = max(0.0, 1.0 - ratio * ratio * ratio * ratio);
        var attenuation = cutoff * cutoff / max(distance * distance, 0.01);
        let spot = lights[SPOT_DIRECTIONS + i];
        if spot.w >= 0.0 {
            let cone = dot(normalize(spot.xyz), -toLight);
            attenuation *= smoothstep(spot.w, lights[SPOT_INNER + i].x, cone);
        }
        if attenuation > 0.0 && !blocked(origin, toLight, voxel, distance - voxel) {
            direct += lights[LOCAL_RADIANCE + i].rgb * attenuation * facing / PI;
        }
    }

    // Cosine-weighted rays collect what the other cached surfaces send back.
    let side = select(vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), abs(normal.x) > 0.7);
    let tangent = normalize(cross(side, normal));
    let bitangent = cross(normal, tangent);
    let frame = u32(params.cache.y);
    let jitter = hash(vec3u(bitcast<vec3u>(world)), frame);
    let rotation = hash(vec3u(bitcast<vec3u>(world)), frame + 7919u);
    var indirect = vec3f(0.0);
    // A surface that lets light through sends out only its direct light and its emission. Rays pass it and take
    // what lies behind it as well, so a bounce of its own would add light that is already counted, and a closed
    // room would grow brighter with every refresh. The material pass marks such a voxel with a lower alpha.
    if albedo.a > 0.875 {
        for (var ray = 0; ray < RAYS; ray += 1) {
            let share = (f32(ray) + jitter) / f32(RAYS);
            let angle = (f32(ray) + rotation) * GOLDEN_ANGLE * 3.0;
            let radius = sqrt(share);
            let direction = normal * sqrt(1.0 - share) + (tangent * cos(angle) + bitangent * sin(angle)) * radius;
            indirect += gathered(origin, direction, voxel, RANGE);
        }
        indirect /= f32(RAYS);
    }

    let emission = textureLoad(emissionVolume, texel, 0);
    let emitted = emission.rgb * emission.a * EMISSION_SCALE;
    // Direct light and emission are exact; only the bounced part is noisy.
    let known = albedo.rgb * direct + emitted;
    let outgoing = known + albedo.rgb * indirect;
    let stored = storedRadiance(level, texel);
    var weight = params.cache.z;
    if brick.coordinate.w == 2 {
        weight = max(weight, CHANGED_WEIGHT);
    }
    // An empty voxel, or a brick that moved to a new place, keeps nothing of what it stored.
    if stored.a < 0.5 || brick.coordinate.w == 1 {
        weight = 1.0;
    }
    // The bounced light settles over many refreshes, so that its noise averages out. The stored radiance never
    // stays below the exact part, so that light that arrives shows at once.
    results[slot] = vec4f(max(mix(stored.rgb, outgoing, weight), known), 1.0);
}
