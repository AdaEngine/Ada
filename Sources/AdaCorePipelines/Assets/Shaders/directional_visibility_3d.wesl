import package::global_illumination_trace_3d::{sky, depthImage, levelAt, sceneDistance, worldPosition, leaveNeighbours, phase, surfaceNormal};

// The part of each directional light that the scene field lets through, traced once per half-resolution pixel from the
// depth and normals of the prepass. The three additional lights of the image go to rgb in their order, the sun to
// alpha. The start of each ray moves within a voxel from frame to frame; `sky_visibility_filter_3d` averages the
// start points of a block and blends the result with the reprojected history, so that shadows have smooth edges and
// follow their occluders.

const SUN_STEPS: i32 = 64;
const SUN_RANGE: f32 = 60.0;
// Penumbra width per unit of distance.
const SUN_CONE: f32 = 0.01;

@group(0) @binding(15) var lightsOutput: texture_storage_2d<rgba16float, write>;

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

@compute @workgroup_size(8, 8)
fn directional_visibility(@builtin(global_invocation_id) id: vec3u) {
    let outputSize = vec2i(textureDimensions(lightsOutput));
    let pixel = vec2i(id.xy);
    if any(pixel >= outputSize) {
        return;
    }
    let depth = textureLoad(depthImage, pixel, 0).x;
    if depth >= 1.0 {
        textureStore(lightsOutput, pixel, vec4f(1.0));
        return;
    }
    let position = worldPosition(pixel, depth);
    let normal = surfaceNormal(pixel, position);
    textureStore(lightsOutput, pixel, vec4f(
        lightVisibility(sky.additional[0], position, normal, pixel),
        lightVisibility(sky.additional[1], position, normal, pixel),
        lightVisibility(sky.additional[2], position, normal, pixel),
        lightVisibility(sky.sun, position, normal, pixel)
    ));
}
