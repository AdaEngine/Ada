// Half-resolution sky visibility and bounced light: cones are traced through the scene distance field from the
// depth prepass. The part that reaches the sky is the visibility; the rays that hit a cached surface bring back
// the light that the surface cache stores for it. Both are blended with the reprojected result of the previous
// frames. `sky_visibility_filter_3d` smooths them. The part of the sun that reaches the surface is traced once
// per pixel from a point that changes from frame to frame, blended with a shorter history so that shadows follow
// their occluders, and stored in the alpha channel of the bounced light. Up to three more directional lights are
// traced the same way into the channels of a third target.

const LEVELS: i32 = 4;
const RESOLUTION: i32 = 128;
const STEPS: i32 = 48;
// The weight of the new frame in the sun visibility; the sky and the bounced light use the camera's weight.
const SUN_HISTORY_WEIGHT: f32 = 0.5;
const RANGE: f32 = 20.0;
// Cone radius per unit of distance.
const CONE: f32 = 0.05;
const RAYS: i32 = 4;
const GOLDEN_ANGLE: f32 = 2.39996323;
// Light that one sample brings back is bounded, so that a bright emitter does not leave fireflies.
const SAMPLE_LIMIT: f32 = 16.0;
const SUN_STEPS: i32 = 64;
const SUN_RANGE: f32 = 60.0;
// Penumbra width per unit of distance.
const SUN_CONE: f32 = 0.01;

struct Sky {
    viewProjection: mat4x4f,
    inverseViewProjection: mat4x4f,
    previousViewProjection: mat4x4f,
    // xyz: camera position, w: frame number.
    camera: vec4f,
    // xyz: camera position of the history, w: weight of the new frame, 1 without history.
    previousCamera: vec4f,
    // The camera viewport in full-resolution pixels.
    viewport: vec4f,
    // xyz: first voxel covered by the level; w: voxel size.
    levels: array<vec4f, 4>,
    // xyz: direction to the sun in world space, w: 1 when the sun is traced.
    sun: vec4f,
    // The additional directional lights of the image, in its order: xyz direction to the light, w: 1 when traced.
    additional: array<vec4f, 3>,
    // x: 1 when the field holds geometry that lights its neighbours without blocking light.
    field: vec4f,
}

@group(0) @binding(0) var depthImage: texture_2d<f32>;
@group(0) @binding(1) var level0: texture_3d<f32>;
@group(0) @binding(2) var level1: texture_3d<f32>;
@group(0) @binding(3) var level2: texture_3d<f32>;
@group(0) @binding(4) var level3: texture_3d<f32>;
@group(0) @binding(5) var historyImage: texture_2d<f32>;
@group(0) @binding(6) var outputImage: texture_storage_2d<rgba16float, write>;
@group(0) @binding(7) var<uniform> sky: Sky;
@group(0) @binding(8) var fieldSampler: sampler;
@group(0) @binding(9) var indirectOutput: texture_storage_2d<rgba16float, write>;
@group(0) @binding(10) var indirectHistory: texture_2d<f32>;
@group(0) @binding(11) var radiance0: texture_3d<f32>;
@group(0) @binding(12) var radiance1: texture_3d<f32>;
@group(0) @binding(13) var radiance2: texture_3d<f32>;
@group(0) @binding(14) var radiance3: texture_3d<f32>;
@group(0) @binding(15) var lightsOutput: texture_storage_2d<rgba16float, write>;
@group(0) @binding(16) var lightsHistory: texture_2d<f32>;
@group(0) @binding(17) var lightOnly0: texture_3d<f32>;
@group(0) @binding(18) var lightOnly1: texture_3d<f32>;
@group(0) @binding(19) var lightOnly2: texture_3d<f32>;
@group(0) @binding(20) var lightOnly3: texture_3d<f32>;

// The light that the rays of the current pixel brought back from cached surfaces.
var<private> bounced: vec3f;

// The radiance the cached surfaces send out around a position. The alpha channel is the coverage of surfaces,
// so that empty voxels around a surface do not darken it.
fn cachedRadiance(level: i32, position: vec3f) -> vec3f {
    let uvw = position / (sky.levels[level].w * f32(RESOLUTION));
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

// The finest level whose window holds all eight samples around the position, or -1.
fn levelAt(position: vec3f) -> i32 {
    for (var level = 0; level < LEVELS; level += 1) {
        let window = sky.levels[level];
        let grid = position / window.w - window.xyz;
        if all(grid >= vec3f(1.0)) && all(grid < vec3f(f32(RESOLUTION) - 1.0)) {
            return level;
        }
    }
    return -1;
}

// Trilinear in hardware. The volumes wrap, so the coordinate repeats. The distance to the geometry that blocks light.
fn sceneDistance(level: i32, position: vec3f) -> f32 {
    let uvw = position / (sky.levels[level].w * f32(RESOLUTION));
    switch level {
        case 0: { return textureSampleLevel(level0, fieldSampler, uvw, 0.0).x; }
        case 1: { return textureSampleLevel(level1, fieldSampler, uvw, 0.0).x; }
        case 2: { return textureSampleLevel(level2, fieldSampler, uvw, 0.0).x; }
        default: { return textureSampleLevel(level3, fieldSampler, uvw, 0.0).x; }
    }
}

// The distance to the geometry that lights its neighbours without blocking light, read only when the field holds
// such geometry.
fn lightOnlyDistance(level: i32, position: vec3f) -> f32 {
    if sky.field.x < 0.5 {
        return 1.0e9;
    }
    let uvw = position / (sky.levels[level].w * f32(RESOLUTION));
    switch level {
        case 0: { return textureSampleLevel(lightOnly0, fieldSampler, uvw, 0.0).x; }
        case 1: { return textureSampleLevel(lightOnly1, fieldSampler, uvw, 0.0).x; }
        case 2: { return textureSampleLevel(lightOnly2, fieldSampler, uvw, 0.0).x; }
        default: { return textureSampleLevel(lightOnly3, fieldSampler, uvw, 0.0).x; }
    }
}

// The part of a cone that reaches the sky. Geometry that only lights its neighbours adds its light to the first
// cone that meets it and blocks nothing.
fn cone(origin: vec3f, direction: vec3f, startVoxel: f32) -> f32 {
    var travelled = startVoxel;
    var visibility = 1.0;
    var passed = false;
    for (var i = 0; i < STEPS; i += 1) {
        let position = origin + direction * travelled;
        let level = levelAt(position);
        if level < 0 {
            break;
        }
        let voxel = sky.levels[level].w;
        let distance = sceneDistance(level, position);
        if distance < 0.5 * voxel {
            // Look a little out of the surface: the hit lies half a voxel above the thickened one.
            bounced += cachedRadiance(level, position - direction * 0.25 * voxel);
            return 0.0;
        }
        var step = distance;
        if !passed {
            let lightOnly = lightOnlyDistance(level, position);
            if lightOnly < 0.5 * voxel {
                bounced += cachedRadiance(level, position - direction * 0.25 * voxel);
                passed = true;
            } else {
                step = min(step, lightOnly);
            }
        }
        // Stored distances stop at four voxels. The cone is not allowed to grow wider than that, so its
        // occlusion fades out continuously instead of ending at an edge.
        visibility = min(visibility, clamp(distance / min(travelled * CONE, 3.9 * voxel), 0.0, 1.0));
        // At least a whole voxel, so that a ray running along a corner still reaches its end. A thickened wall
        // stays wider than that, so it cannot be stepped over.
        travelled += max(step, voxel);
        if travelled > RANGE {
            break;
        }
    }
    return visibility;
}

fn worldPosition(pixel: vec2i, depth: f32) -> vec3f {
    // The depth prepass has half the resolution of the view.
    let uv = ((vec2f(pixel) + vec2f(0.5)) * 2.0 - sky.viewport.xy) / sky.viewport.zw;
    let world = sky.inverseViewProjection * vec4f(uv * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0), depth, 1.0);
    return world.xyz / world.w;
}

// The position difference to the nearer of two neighbours, so that silhouettes do not bend the normal.
fn difference(pixel: vec2i, axis: vec2i, center: vec3f, size: vec2i) -> vec3f {
    let forwardPixel = min(pixel + axis, size - vec2i(1));
    let backwardPixel = max(pixel - axis, vec2i(0));
    let forward = worldPosition(forwardPixel, textureLoad(depthImage, forwardPixel, 0).x) - center;
    let backward = center - worldPosition(backwardPixel, textureLoad(depthImage, backwardPixel, 0).x);
    if forwardPixel.x == pixel.x && forwardPixel.y == pixel.y {
        return backward;
    }
    if backwardPixel.x == pixel.x && backwardPixel.y == pixel.y {
        return forward;
    }
    if dot(forward, forward) < dot(backward, backward) {
        return forward;
    }
    return backward;
}

// A receiver in a corner starts inside the thickened neighbouring surface. Move it out along its own surface.
fn leaveNeighbours(level: i32, origin: vec3f, normal: vec3f) -> vec3f {
    let voxel = sky.levels[level].w;
    let clearance = sceneDistance(level, origin);
    if clearance >= voxel {
        return origin;
    }
    let x = vec3f(voxel, 0.0, 0.0);
    let y = vec3f(0.0, voxel, 0.0);
    let z = vec3f(0.0, 0.0, voxel);
    let gradient = vec3f(
        sceneDistance(level, origin + x) - sceneDistance(level, origin - x),
        sceneDistance(level, origin + y) - sceneDistance(level, origin - y),
        sceneDistance(level, origin + z) - sceneDistance(level, origin - z)
    );
    let along = gradient - normal * dot(gradient, normal);
    if dot(along, along) < 1.0e-8 {
        return origin;
    }
    return origin + normalize(along) * (voxel - clearance);
}

// Whether another surface faces the receiver closer than the two voxels that the trace steps off it. Checked one,
// one and a half and two voxels out: a point inside another surface, or one whose field grows back toward the
// receiver, has that surface in front. A surface beside the receiver, as a wall next to a floor, is left to
// `leaveNeighbours`: its field grows along the receiver. Behind a thin floor the field grows away from it again,
// so the nearer points decide.
fn facesNearSurface(level: i32, position: vec3f, normal: vec3f) -> bool {
    let voxel = sky.levels[level].w;
    let x = vec3f(voxel, 0.0, 0.0);
    let y = vec3f(0.0, voxel, 0.0);
    let z = vec3f(0.0, 0.0, voxel);
    for (var step = 2; step <= 4; step += 1) {
        let point = position + normal * (0.5 * f32(step) * voxel);
        let distance = sceneDistance(level, point);
        if distance >= 0.5 * voxel {
            continue;
        }
        // The receiver's own surface is at least half a voxel away here, so this lies in another one.
        if distance < -0.25 * voxel {
            return true;
        }
        let gradient = vec3f(
            sceneDistance(level, point + x) - sceneDistance(level, point - x),
            sceneDistance(level, point + y) - sceneDistance(level, point - y),
            sceneDistance(level, point + z) - sceneDistance(level, point - z)
        );
        let length2 = dot(gradient, gradient);
        // Between two surfaces that are equally near the field is flat; the receiver is enclosed.
        if length2 < 1.0e-8 || dot(gradient, normal) < -0.5 * sqrt(length2) {
            return true;
        }
    }
    return false;
}

// The part of the sun that reaches the position. Beyond the last level the light is not occluded.
// The start moves within a voxel from frame to frame, so that the blended result has a smooth edge instead of
// the steps of the voxels and of the half-resolution pixels.
fn sunVisibility(position: vec3f, normal: vec3f, pixel: vec2i) -> f32 {
    return lightVisibility(sky.sun, position, normal, pixel);
}

// The part of a directional light that reaches the position; 1 for a light that is not traced.
fn lightVisibility(light: vec4f, position: vec3f, normal: vec3f, pixel: vec2i) -> f32 {
    if light.w < 0.5 {
        return 1.0;
    }
    let first = levelAt(position);
    if first < 0 {
        return 1.0;
    }
    let voxel = sky.levels[first].w;
    let frame = f32(sky.camera.w % 64.0);
    let stratum = f32(phase(pixel));
    let u = fract((stratum + 0.5) / 16.0 + frame * 0.6180340);
    let v = fract(stratum * 0.3819660 + frame * 0.7548777);
    let side = select(vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), abs(normal.x) > 0.7);
    let tangent = normalize(cross(side, normal));
    let bitangent = cross(normal, tangent);
    let shift = (tangent * (u - 0.5) + bitangent * (v - 0.5)) * voxel;
    let toLight = normalize(light.xyz);
    // Leave the thickened receiving surface. A larger offset would move the shadows of nearby objects.
    let origin = leaveNeighbours(first, position + normal * (1.25 * voxel) + shift, normal);
    var travelled = voxel;
    var visibility = 1.0;
    for (var i = 0; i < SUN_STEPS; i += 1) {
        let point = origin + toLight * travelled;
        let level = levelAt(point);
        if level < 0 {
            break;
        }
        let size = sky.levels[level].w;
        let distance = sceneDistance(level, point);
        // The stored surface is already thickened by half a voxel, so only the inside blocks the sun.
        if distance < 0.1 * size {
            return 0.0;
        }
        // Stored distances stop at four voxels, so the penumbra cannot grow wider than that.
        visibility = min(visibility, clamp(distance / min(travelled * SUN_CONE, 3.9 * size), 0.0, 1.0));
        // Half a voxel at least: the thickened shell of a thin surface is one voxel wide and cannot be stepped over.
        travelled += max(distance, 0.5 * size);
        if travelled > SUN_RANGE {
            break;
        }
    }
    return visibility;
}

// Every 4x4 block of pixels holds each phase once, so the filter pass gathers all strata from any block.
fn phase(pixel: vec2i) -> i32 {
    var bayer = array<i32, 16>(0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
    let wrapped = pixel & vec2i(3);
    return bayer[wrapped.y * 4 + wrapped.x];
}

// Cosine-weighted rays over the hemisphere of the surface. A pixel takes one ray from each of four elevation
// bands; the set turns from frame to frame, so that any opening is eventually sampled.
fn skyVisibility(position: vec3f, normal: vec3f, pixel: vec2i) -> f32 {
    let level = levelAt(position);
    if level < 0 {
        return 1.0;
    }
    let voxel = sky.levels[level].w;
    // Leave the receiving surface, including its thickening, before tracing.
    var origin = position + normal * (2.0 * voxel);
    if facesNearSurface(level, position, normal) {
        // A surface in front, as the floor under a ball, would be stepped into or through: two voxels out lies
        // inside or behind a thin floor, and the cones could leave through its far side. Start just outside the
        // receiver, so that they meet that surface; one that touches the receiver hides the sky entirely.
        origin = position + normal * voxel;
        if sceneDistance(level, origin) < 0.5 * voxel {
            bounced = cachedRadiance(level, origin) * f32(RAYS);
            return 0.0;
        }
    } else {
        origin = leaveNeighbours(level, origin, normal);
    }
    let side = select(vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), abs(normal.x) > 0.7);
    let tangent = normalize(cross(side, normal));
    let bitangent = cross(normal, tangent);
    let frame = f32(sky.camera.w % 64.0);
    let offset = fract(frame * 0.7548777);
    var sum = 0.0;
    for (var ray = 0; ray < RAYS; ray += 1) {
        let index = f32(ray * 16 + phase(pixel));
        let share = (index + offset) / f32(16 * RAYS);
        let angle = (index + frame * 7.0) * GOLDEN_ANGLE;
        let radius = sqrt(share);
        let direction = normal * sqrt(1.0 - share) + (tangent * cos(angle) + bitangent * sin(angle)) * radius;
        sum += cone(origin, direction, voxel);
    }
    return sum / f32(RAYS);
}

fn encodeNormal(normal: vec3f) -> vec2f {
    let projected = normal.xy / (abs(normal.x) + abs(normal.y) + abs(normal.z));
    if normal.z >= 0.0 {
        return projected;
    }
    return (vec2f(1.0) - abs(projected.yx)) * select(vec2f(-1.0), vec2f(1.0), projected >= vec2f(0.0));
}

@compute @workgroup_size(8, 8)
fn sky_visibility(@builtin(global_invocation_id) id: vec3u) {
    let outputSize = vec2i(textureDimensions(outputImage));
    let pixel = vec2i(id.xy);
    if any(pixel >= outputSize) {
        return;
    }
    let size = vec2i(textureDimensions(depthImage));
    let depth = textureLoad(depthImage, pixel, 0).x;
    if depth >= 1.0 {
        textureStore(outputImage, pixel, vec4f(1.0, 1.0e6, 0.0, 0.0));
        textureStore(indirectOutput, pixel, vec4f(0.0, 0.0, 0.0, 1.0));
        textureStore(lightsOutput, pixel, vec4f(1.0));
        return;
    }
    let position = worldPosition(pixel, depth);
    var normal = cross(difference(pixel, vec2i(1, 0), position, size), difference(pixel, vec2i(0, 1), position, size));
    let toCamera = sky.camera.xyz - position;
    if dot(normal, normal) < 1.0e-20 {
        normal = toCamera;
    }
    normal = normalize(normal);
    if dot(normal, toCamera) < 0.0 {
        normal = -normal;
    }
    bounced = vec3f(0.0);
    var visibility = skyVisibility(position, normal, pixel);
    var indirect = vec4f(bounced / f32(RAYS), sunVisibility(position, normal, pixel));
    var lights = vec4f(
        lightVisibility(sky.additional[0], position, normal, pixel),
        lightVisibility(sky.additional[1], position, normal, pixel),
        lightVisibility(sky.additional[2], position, normal, pixel),
        1.0
    );
    let distance = length(toCamera);
    if sky.previousCamera.w < 1.0 {
        let clip = sky.previousViewProjection * vec4f(position, 1.0);
        if clip.w > 0.0 {
            let uv = clip.xy / clip.w * vec2f(0.5, -0.5) + vec2f(0.5);
            if all(uv >= vec2f(0.0)) && all(uv < vec2f(1.0)) {
                let previousPixel = (vec2i(sky.viewport.xy + uv * sky.viewport.zw)) / 2;
                let history = textureLoad(historyImage, clamp(previousPixel, vec2i(0), outputSize - vec2i(1)), 0);
                let expected = length(sky.previousCamera.xyz - position);
                if abs(history.g - expected) < 0.05 * expected + 0.05 {
                    visibility = mix(history.r, visibility, sky.previousCamera.w);
                    // The sun follows faster than the bounced light: a shadow that lags behind its occluder lights
                    // covered surfaces. The filter averages the start points of the trace within each block.
                    let weights = vec4f(vec3f(sky.previousCamera.w), max(sky.previousCamera.w, SUN_HISTORY_WEIGHT));
                    indirect = mix(textureLoad(indirectHistory, clamp(previousPixel, vec2i(0), outputSize - vec2i(1)), 0), indirect, weights);
                    let lightWeight = max(sky.previousCamera.w, SUN_HISTORY_WEIGHT);
                    lights = mix(textureLoad(lightsHistory, clamp(previousPixel, vec2i(0), outputSize - vec2i(1)), 0), lights, lightWeight);
                }
            }
        }
    }
    textureStore(outputImage, pixel, vec4f(visibility, distance, encodeNormal(normal)));
    textureStore(indirectOutput, pixel, indirect);
    textureStore(lightsOutput, pixel, lights);
}
