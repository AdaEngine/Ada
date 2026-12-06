// Half-resolution sky visibility: cones are traced through the scene distance field from the depth prepass,
// and blended with the reprojected result of the previous frames. `sky_visibility_filter_3d` smooths it.

const LEVELS: i32 = 4;
const RESOLUTION: i32 = 128;
const STEPS: i32 = 48;
const RANGE: f32 = 20.0;
// Cone radius per unit of distance.
const CONE: f32 = 0.05;
const RAYS: i32 = 4;
const GOLDEN_ANGLE: f32 = 2.39996323;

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

// Trilinear in hardware. The volumes wrap, so the coordinate repeats.
fn sceneDistance(level: i32, position: vec3f) -> f32 {
    let uvw = position / (sky.levels[level].w * f32(RESOLUTION));
    switch level {
        case 0: { return textureSampleLevel(level0, fieldSampler, uvw, 0.0).x; }
        case 1: { return textureSampleLevel(level1, fieldSampler, uvw, 0.0).x; }
        case 2: { return textureSampleLevel(level2, fieldSampler, uvw, 0.0).x; }
        default: { return textureSampleLevel(level3, fieldSampler, uvw, 0.0).x; }
    }
}

// The part of a cone that reaches the sky.
fn cone(origin: vec3f, direction: vec3f, startVoxel: f32) -> f32 {
    var travelled = startVoxel;
    var visibility = 1.0;
    for (var i = 0; i < STEPS; i += 1) {
        let position = origin + direction * travelled;
        let level = levelAt(position);
        if level < 0 {
            break;
        }
        let voxel = sky.levels[level].w;
        let distance = sceneDistance(level, position);
        if distance < 0.5 * voxel {
            return 0.0;
        }
        // Stored distances stop at four voxels. The cone is not allowed to grow wider than that, so its
        // occlusion fades out continuously instead of ending at an edge.
        visibility = min(visibility, clamp(distance / min(travelled * CONE, 3.9 * voxel), 0.0, 1.0));
        // At least a whole voxel, so that a ray running along a corner still reaches its end. A thickened wall
        // stays wider than that, so it cannot be stepped over.
        travelled += max(distance, voxel);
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
    let origin = leaveNeighbours(level, position + normal * (2.0 * voxel), normal);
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
    var visibility = skyVisibility(position, normal, pixel);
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
                }
            }
        }
    }
    textureStore(outputImage, pixel, vec4f(visibility, distance, encodeNormal(normal)));
}
