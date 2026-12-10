import package::global_illumination_trace_3d::{sky, depthImage, normalImage, worldPosition, decodeNormal};

// Resolves the visibility of the directional lights: their per-pixel trace is averaged over a 4x4 block of pixels of
// the same surface, which holds every start point of the trace, and blended with the reprojected result of the
// previous frames. That history is first clamped to the range of the block, so that a surface the camera uncovers
// does not keep the light of the one before it. The sky and the bounced light come from the screen probes.

// The weight of the new frame in the directional lights: shadows follow their occluders within a few frames.
const LIGHTS_FRAME_WEIGHT: f32 = 0.5;

// This frame's trace of the directional lights, this frame's result, and the resolved result of the previous frame.
@group(0) @binding(34) var lightsInput: texture_2d<f32>;
@group(0) @binding(35) var lightsOutput: texture_storage_2d<rgba16float, write>;
@group(0) @binding(36) var lightsHistory: texture_2d<f32>;

// Whether a neighbour lies on the surface of the centre: a similar view depth and normal in the prepass.
fn sameSurface(center: vec4f, neighbor: vec4f) -> bool {
    return neighbor.z > 0.0 && abs(neighbor.z - center.z) < 0.05 * center.z + 0.05
        && dot(decodeNormal(neighbor.xy), decodeNormal(center.xy)) > 0.9;
}

@compute @workgroup_size(8, 8)
fn sky_visibility_filter(@builtin(global_invocation_id) id: vec3u) {
    let size = vec2i(textureDimensions(lightsOutput));
    let pixel = vec2i(id.xy);
    if any(pixel >= size) {
        return;
    }
    let surface = textureLoad(normalImage, pixel, 0);
    let rawLights = textureLoad(lightsInput, pixel, 0);
    if surface.z <= 0.0 {
        // Nothing drew here: the sky, or a surface without prepass normals.
        textureStore(lightsOutput, pixel, rawLights);
        return;
    }
    var lightsSum = vec4f(0.0);
    var lightsLow = rawLights;
    var lightsHigh = rawLights;
    var count = 0.0;
    for (var y = -2; y < 2; y += 1) {
        for (var x = -2; x < 2; x += 1) {
            let texel = clamp(pixel + vec2i(x, y), vec2i(0), size - vec2i(1));
            if sameSurface(surface, textureLoad(normalImage, texel, 0)) {
                let lights = textureLoad(lightsInput, texel, 0);
                lightsSum += lights;
                lightsLow = min(lightsLow, lights);
                lightsHigh = max(lightsHigh, lights);
                count += 1.0;
            }
        }
    }
    var lights = rawLights;
    if count > 0.0 {
        lights = lightsSum / count;
    }

    // Blend with the previous frames where this surface was on screen.
    if sky.previousCamera.w < 1.0 {
        let position = worldPosition(pixel, textureLoad(depthImage, pixel, 0).x);
        let clip = sky.previousViewProjection * vec4f(position, 1.0);
        if clip.w > 0.0 {
            let uv = clip.xy / clip.w * vec2f(0.5, -0.5) + vec2f(0.5);
            if all(uv >= vec2f(0.0)) && all(uv < vec2f(1.0)) {
                let previousPixel = clamp(vec2i(sky.viewport.xy + uv * sky.viewport.zw) / 2, vec2i(0), size - vec2i(1));
                let history = clamp(textureLoad(lightsHistory, previousPixel, 0), lightsLow, lightsHigh);
                lights = mix(history, lights, max(sky.previousCamera.w, LIGHTS_FRAME_WEIGHT));
            }
        }
    }
    textureStore(lightsOutput, pixel, lights);
}
