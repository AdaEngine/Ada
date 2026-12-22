// The shared part of the half-resolution traces of dynamic global illumination: the view uniform, the scene
// distance field and the surface cache it reads, the depth and normals of the prepass, and the cone trace through
// the field. `screen_probe_trace_3d` traces the sky and bounced light of the screen probes with it,
// `directional_visibility_3d` the directional lights, and `sky_visibility_filter_3d` reads the surfaces to filter them.

const LEVELS: i32 = 4;
const RESOLUTION: i32 = 128;
const STEPS: i32 = 48;
const RANGE: f32 = 20.0;
// Light that one sample brings back is bounded, so that a bright emitter does not leave fireflies.
const SAMPLE_LIMIT: f32 = 16.0;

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
    // The previous raster projection, including the previous frame's jitter.
    previousDrawViewProjection: mat4x4f,
}

@group(0) @binding(0) var depthImage: texture_2d<f32>;
@group(0) @binding(1) var level0: texture_3d<f32>;
@group(0) @binding(2) var level1: texture_3d<f32>;
@group(0) @binding(3) var level2: texture_3d<f32>;
@group(0) @binding(4) var level3: texture_3d<f32>;
@group(0) @binding(7) var<uniform> sky: Sky;
@group(0) @binding(8) var fieldSampler: sampler;
@group(0) @binding(11) var radiance0: texture_3d<f32>;
@group(0) @binding(12) var radiance1: texture_3d<f32>;
@group(0) @binding(13) var radiance2: texture_3d<f32>;
@group(0) @binding(14) var radiance3: texture_3d<f32>;
@group(0) @binding(17) var lightOnly0: texture_3d<f32>;
@group(0) @binding(18) var lightOnly1: texture_3d<f32>;
@group(0) @binding(19) var lightOnly2: texture_3d<f32>;
@group(0) @binding(20) var lightOnly3: texture_3d<f32>;
// The interpolated world normal of the prepass, octahedral-encoded in xy; z holds the view depth, 0 where nothing drew.
@group(0) @binding(21) var normalImage: texture_2d<f32>;

// The light that the rays of the current pixel brought back from cached surfaces.
var<private> bounced: vec3f;
// How far the last cone travelled before it hit a surface; the range of the field when it saw the sky.
var<private> hitTravel: f32;

// The radiance the cached surfaces send out around a position. The alpha channel is the coverage of surfaces,
// so that empty voxels around a surface do not darken it.
fn cachedSample(level: i32, position: vec3f) -> vec4f {
    let uvw = position / (sky.levels[level].w * f32(RESOLUTION));
    switch level {
        case 0: { return textureSampleLevel(radiance0, fieldSampler, uvw, 0.0); }
        case 1: { return textureSampleLevel(radiance1, fieldSampler, uvw, 0.0); }
        case 2: { return textureSampleLevel(radiance2, fieldSampler, uvw, 0.0); }
        default: { return textureSampleLevel(radiance3, fieldSampler, uvw, 0.0); }
    }
}

// The cached light at a position just outside a surface, filtered along the surface (research.md R8): the sample
// there and four more one voxel away along two tangents of the field's gradient, weighted 2, 1, 1, 1, 1. A sample
// counts only where the field puts it as far from the surface as the first, within half a voxel, and where surfaces
// cover it, so that light from another surface is not mixed in and the cache's voxels do not show as patches.
fn cachedRadiance(level: i32, position: vec3f) -> vec3f {
    let cacheVoxel = sky.levels[level].w;
    let cacheDistance = sceneDistance(level, position);
    var cacheSum = vec3f(0.0);
    var cacheWeight = 0.0;
    let cacheCentre = cachedSample(level, position);
    if cacheCentre.a >= 0.05 {
        cacheSum += 2.0 * min(cacheCentre.rgb / cacheCentre.a, vec3f(SAMPLE_LIMIT));
        cacheWeight += 2.0;
    }
    let cacheStep = 0.5 * cacheVoxel;
    let cacheGradient = vec3f(
        sceneDistance(level, position + vec3f(cacheStep, 0.0, 0.0)) - sceneDistance(level, position - vec3f(cacheStep, 0.0, 0.0)),
        sceneDistance(level, position + vec3f(0.0, cacheStep, 0.0)) - sceneDistance(level, position - vec3f(0.0, cacheStep, 0.0)),
        sceneDistance(level, position + vec3f(0.0, 0.0, cacheStep)) - sceneDistance(level, position - vec3f(0.0, 0.0, cacheStep))
    );
    if dot(cacheGradient, cacheGradient) > 1.0e-10 {
        let cacheNormal = normalize(cacheGradient);
        let cacheHelper = select(vec3f(0.0, 1.0, 0.0), vec3f(1.0, 0.0, 0.0), abs(cacheNormal.y) > 0.9);
        let cacheTangent = normalize(cross(cacheHelper, cacheNormal));
        let cacheBitangent = cross(cacheNormal, cacheTangent);
        let cacheSides = array<vec3f, 4>(cacheTangent, -cacheTangent, cacheBitangent, -cacheBitangent);
        for (var side = 0; side < 4; side += 1) {
            let cacheAt = position + cacheSides[side] * cacheVoxel;
            if abs(sceneDistance(level, cacheAt) - cacheDistance) < 0.5 * cacheVoxel {
                let cacheSampled = cachedSample(level, cacheAt);
                if cacheSampled.a >= 0.05 {
                    cacheSum += min(cacheSampled.rgb / cacheSampled.a, vec3f(SAMPLE_LIMIT));
                    cacheWeight += 1.0;
                }
            }
        }
    }
    if cacheWeight <= 0.0 {
        return vec3f(0.0);
    }
    return cacheSum / cacheWeight;
}

// The finest level whose window holds all eight samples around the position, or -1.
fn levelAt(position: vec3f) -> i32 {
    for (var level = 0; level < LEVELS; level += 1) {
        let window = sky.levels[level];
        let cell = position / window.w - window.xyz;
        if all(cell >= vec3f(1.0)) && all(cell < vec3f(f32(RESOLUTION) - 1.0)) {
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

// The part of a cone that reaches the sky, with `spread` its radius per unit of distance. Geometry that only lights
// its neighbours adds its light to the first cone that meets it and blocks nothing. Sets `hitTravel`.
fn coneSpread(origin: vec3f, direction: vec3f, startVoxel: f32, spread: f32) -> f32 {
    var travelled = startVoxel;
    hitTravel = RANGE;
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
            hitTravel = travelled;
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
        visibility = min(visibility, clamp(distance / min(travelled * spread, 3.9 * voxel), 0.0, 1.0));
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

// Whether another surface faces the receiver closer than the two voxels that the trace steps off it.
// A thin blocker can already be opening after a full voxel, so first check for a decreasing negative
// distance half a voxel out. At one, one and a half, and two voxels, also check whether the field grows
// back toward the receiver. A surface beside the receiver is left to `leaveNeighbours`: its field grows
// along the receiver.
fn facesNearSurface(level: i32, position: vec3f, normal: vec3f) -> bool {
    let voxel = sky.levels[level].w;
    let x = vec3f(voxel, 0.0, 0.0);
    let y = vec3f(0.0, voxel, 0.0);
    let z = vec3f(0.0, 0.0, voxel);
    let halfStep = normal * (0.5 * voxel);
    let nearDistance = sceneDistance(level, position + halfStep);
    if nearDistance < -0.25 * voxel && nearDistance < sceneDistance(level, position) {
        return true;
    }
    for (var step = 2; step <= 4; step += 1) {
        let point = position + normal * (0.5 * f32(step) * voxel);
        let distance = sceneDistance(level, point);
        if distance >= 0.5 * voxel {
            continue;
        }
        // An open mesh is thickened in both the mesh grid and the scene grid. A coarse
        // receiver can still have negative distance here. Check whether the field is
        // opening along the normal before treating that negative sample as a blocker.
        if distance < -0.25 * voxel {
            let behind = sceneDistance(level, point - halfStep);
            let ahead = sceneDistance(level, point + halfStep);
            if distance <= behind || ahead <= distance {
                return true;
            }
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

// Every 4x4 block of pixels holds each phase once, so the filter pass gathers all strata from any block.
fn phase(pixel: vec2i) -> i32 {
    var bayer = array<i32, 16>(0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
    let wrapped = pixel & vec2i(3);
    return bayer[wrapped.y * 4 + wrapped.x];
}

fn decodeNormal(encoded: vec2f) -> vec3f {
    var normal = vec3f(encoded, 1.0 - abs(encoded.x) - abs(encoded.y));
    if normal.z < 0.0 {
        normal = vec3f((vec2f(1.0) - abs(encoded.yx)) * select(vec2f(-1.0), vec2f(1.0), encoded >= vec2f(0.0)), normal.z);
    }
    return normalize(normal);
}

// The world normal of the surface at a pixel of the prepass, turned toward the camera. The interpolated normal of
// the mesh where the prepass drew one: smooth across the facets of a curved mesh, and it follows normal-less
// shading. Otherwise rebuilt from the depth of the neighbours.
fn surfaceNormal(pixel: vec2i, position: vec3f) -> vec3f {
    let toCamera = sky.camera.xyz - position;
    let surface = textureLoad(normalImage, pixel, 0);
    var normal: vec3f;
    if surface.z > 0.0 {
        normal = decodeNormal(surface.xy);
    } else {
        let size = vec2i(textureDimensions(depthImage));
        normal = cross(difference(pixel, vec2i(1, 0), position, size), difference(pixel, vec2i(0, 1), position, size));
        if dot(normal, normal) < 1.0e-20 {
            normal = toCamera;
        }
        normal = normalize(normal);
    }
    if dot(normal, toCamera) < 0.0 {
        normal = -normal;
    }
    return normal;
}
