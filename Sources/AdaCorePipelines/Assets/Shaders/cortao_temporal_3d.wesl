// CORTAO temporal accumulation. The reference implementation leaves this stage to the application: its occlusion is
// noisy by design, and a different random seed every frame lets history average the noise away.
//
// The previous frame's accumulated occlusion is reprojected by the camera motion. History is rejected when the surface
// depth no longer matches (disocclusion, moving objects). The matching history taps are interpolated and clamped
// to the range of the current 3x3 neighbourhood, with room for single-frame ray noise.
//
// The weight of the new frame is max(minimum blend, 1 / (history length + 1)), with the history length kept per pixel in a
// second target: a fresh or disoccluded pixel takes its first frames at full weight and converges in a handful of frames,
// then settles to the long exponential average. A fixed small weight would need seconds to clear the noise.
//
// Output 0: r = accumulated occlusion, gb = bent normal (octahedral, 0...1, when enabled), a = view depth of the pixel
// (the next frame's depth test). The bent normal is a view-space direction, so the history is rotated by the camera's
// rotation between the two frames before it is blended. Output 1: r = history length in frames (capped at 255).
import package::cortao_common::{cortaoOctDecode, cortaoOctEncode};
import package::fullscreen::{FullscreenVertex, fullscreenVertex};

struct TemporalUniform {
    // Previous view-projection * inverse(current view): current view space -> previous clip space.
    reprojection: mat4x4f,
    // Current view * inverse(previous view): previous view space -> current view space (directions use w = 0).
    viewRotation: mat4x4f,
    // blend weight of the new frame, history valid (0 or 1), relative depth tolerance, bent normal present (0 or 1)
    parameters: vec4f,
}

@group(0) @binding(0) var positionImage: texture_2d<f32>;
@group(0) @binding(1) var currentOcclusion: texture_2d<f32>;
@group(0) @binding(2) var historyImage: texture_2d<f32>;
@group(0) @binding(3) var nearestSampler: sampler;
@group(0) @binding(4) var<uniform> temporal: TemporalUniform;
@group(0) @binding(5) var historyAge: texture_2d<f32>;

struct TemporalOutput {
    @location(0) color: vec4f,
    @location(1) age: vec4f,
}

@vertex
fn cortao_temporal_vertex(@builtin(vertex_index) index: u32) -> FullscreenVertex {
    return fullscreenVertex(index);
}

@fragment
fn cortao_temporal_fragment(input: FullscreenVertex) -> TemporalOutput {
    let size = vec2i(textureDimensions(currentOcclusion, 0));
    let sourceSize = vec2i(textureDimensions(positionImage, 0));
    let sourcePixel = clamp(vec2i(input.uv * vec2f(sourceSize)), vec2i(0), sourceSize - vec2i(1));
    let pixel = vec2i(input.position.xy);
    let position = textureLoad(positionImage, sourcePixel, 0).xyz;
    let currentSample = textureSampleLevel(currentOcclusion, nearestSampler, input.uv, 0.0);
    let current = currentSample.r;
    if position.z <= 0.0 {
        return TemporalOutput(vec4f(1.0, currentSample.g, currentSample.b, 0.0), vec4f(0.0));
    }

    var lowest = current;
    var highest = current;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let neighbourPixel = clamp(pixel + vec2i(x, y), vec2i(0), size - vec2i(1));
            let neighbour = textureLoad(currentOcclusion, neighbourPixel, 0).r;
            lowest = min(lowest, neighbour);
            highest = max(highest, neighbour);
        }
    }

    var result = current;
    var bent = currentSample.gb;
    var age = 0.0;
    let clip = temporal.reprojection * vec4f(position, 1.0);
    if temporal.parameters.y > 0.5 && clip.w > 0.0 {
        let previousUV = clip.xy / clip.w * vec2f(0.5, -0.5) + vec2f(0.5);
        if all(previousUV >= vec2f(0.0)) && all(previousUV < vec2f(1.0)) {
            // The reprojected position lives at a full-resolution pixel centre. Account for the offset of that
            // G-buffer sample from the half-resolution AO texel before interpolating its history.
            let sampleOffset = (vec2f(sourcePixel) + 0.5) / vec2f(sourceSize) - input.uv;
            let coordinate = (previousUV - sampleOffset) * vec2f(size) - 0.5;
            let base = vec2i(floor(coordinate));
            let subpixel = fract(coordinate);
            let hasBentNormal = temporal.parameters.w > 0.5;
            let depthTolerance = temporal.parameters.z * clip.w;
            var historySum = 0.0;
            var ageSum = 0.0;
            var weightSum = 0.0;
            var bentSum = vec3f(0.0);
            for (var y = 0; y < 2; y++) {
                for (var x = 0; x < 2; x++) {
                    let tap = base + vec2i(x, y);
                    if any(tap < vec2i(0)) || any(tap >= size) {
                        continue;
                    }
                    let history = textureLoad(historyImage, tap, 0);
                    if history.a <= 0.0 || abs(history.a - clip.w) >= depthTolerance {
                        continue;
                    }
                    let weight = (1.0 - abs(f32(x) - subpixel.x)) * (1.0 - abs(f32(y) - subpixel.y));
                    historySum += history.r * weight;
                    ageSum += textureLoad(historyAge, tap, 0).r * weight;
                    if hasBentNormal {
                        bentSum += cortaoOctDecode(history.gb * 2.0 - vec2f(1.0)) * weight;
                    }
                    weightSum += weight;
                }
            }
            if weightSum > 1.0e-4 {
                age = ageSum / weightSum;
                let blend = max(temporal.parameters.x, 1.0 / (age + 1.0));
                // A single ray is about six percentage points of visibility. Keep room for that variation
                // so a noisy neighbourhood cannot replace a settled value on every frame of a turn.
                let margin = 0.06;
                result = mix(clamp(historySum / weightSum, lowest - margin, highest + margin), current, blend);
                if hasBentNormal && dot(bentSum, bentSum) > 0.0001 {
                    let previous = (temporal.viewRotation * vec4f(normalize(bentSum), 0.0)).xyz;
                    let latest = cortaoOctDecode(currentSample.gb * 2.0 - vec2f(1.0));
                    let blended = mix(previous, latest, max(temporal.parameters.x * 0.5, 1.0 / (age + 1.0)));
                    if dot(blended, blended) > 0.0001 {
                        bent = cortaoOctEncode(normalize(blended)) * 0.5 + vec2f(0.5);
                    }
                }
            }
        }
    }
    return TemporalOutput(vec4f(result, bent, position.z), vec4f(min(age + 1.0, 255.0), 0.0, 0.0, 0.0));
}
