import package::global_illumination_trace_3d::{sky, depthImage, normalImage, worldPosition, decodeNormal};
import package::screen_probe_common::{screenProbeWeights, ScreenProbeWeights, probeCoefficients, PROBE_TILE_HALF, PROBE_SKY_ONLY};

// The screen probes resolved at every half-resolution pixel and filtered over time there (research.md R14), as the
// screen probe gather of Lumen does after its probe filters. The probes move with the screen from frame to frame, so a
// pixel that only one or two of them reach, as next to a crease, would take its light from a different set every
// frame; blending each pixel with its own reprojected history holds it still.
//
// Each pixel weighs the probes around it with its prepass position and normal (research.md R7), then blends their
// L1 harmonics of red, green, blue and the sky with the previous frame's at the reprojected position. A history texel
// counts when the view depth and normal it stored agree with the point's in the previous view. The history is clamped
// to the range of the probes the pixel weighs, widened by a share of the light: within that range it is as plausible
// as this frame's mix of them, and a change of the light, or a surface the camera uncovers, moves the range and shows
// within a few frames. The result is four texels in a 2x2 block per pixel, which the shading passes read (`flat3d`).

// The share of this frame in the blended harmonics.
const PIXEL_FRAME_WEIGHT: f32 = 0.3;
// How far the history may lie outside the range of the probes, as a share of this frame's light.
const PIXEL_CLAMP_MARGIN: f32 = 0.2;
// Dark surfaces need an absolute tolerance in harmonic coefficients so small changes do not repeatedly clip history.
const SKY_HISTORY_MARGIN: f32 = 0.015;
const SKY_STABLE_FRAME_WEIGHT: f32 = 0.06;
const SPARSE_FRAME_WEIGHT: f32 = 0.06;

struct ProbeGrid {
    // x, y: tile columns and rows; z: extra probe budget; w: frame.
    tiles: vec4u,
    // x: 1 when the previous frame's probes are a history of this one; w: 1 when the previous frame's resolved
    // harmonics are a history of this one.
    history: vec4u,
}

@group(0) @binding(40) var<uniform> grid: ProbeGrid;
// The filtered harmonics of the previous frame and of this one, and the prepass surface of each: the view depth in x,
// the octahedral normal in yz and whether a probe contributed in w, all 0 where nothing drew.
@group(0) @binding(69) var previousLight: texture_2d<f32>;
@group(0) @binding(70) var lightOutput: texture_storage_2d<rgba16float, write>;
@group(0) @binding(71) var previousDepth: texture_2d<f32>;
@group(0) @binding(72) var depthOutput: texture_storage_2d<rgba16float, write>;

// The texel of channel `channel` (red, green, blue, sky) of a pixel.
fn channelTexel(pixel: vec2i, channel: i32) -> vec2i {
    return pixel * 2 + vec2i(channel & 1, channel >> 1);
}

@compute @workgroup_size(8, 8)
fn screen_probe_resolve(@builtin(global_invocation_id) id: vec3u) {
    let size = vec2i(textureDimensions(depthImage));
    let pixel = vec2i(id.xy);
    if any(pixel >= size) {
        return;
    }
    // Where nothing drew, the whole sky and no bounced light, as beyond the field.
    var result = array<vec4f, 4>(vec4f(0.0), vec4f(0.0), vec4f(0.0), vec4f(PROBE_SKY_ONLY, 0.0, 0.0, 0.0));
    let depth = textureLoad(depthImage, pixel, 0).x;
    let surface = textureLoad(normalImage, pixel, 0);
    let drawn = depth < 1.0 && surface.z > 0.0;
    var found = false;
    if drawn {
        let position = worldPosition(pixel, depth);
        let prepassNormal = decodeNormal(surface.xy);
        var normal = prepassNormal;
        if dot(normal, sky.camera.xyz - position) < 0.0 {
            normal = -normal;
        }
        let tiles = (vec2u(size) + vec2u(PROBE_TILE_HALF - 1u)) / PROBE_TILE_HALF;
        let weights = screenProbeWeights(vec2f(pixel) * 2.0 + vec2f(1.0), position, normal, surface.z, tiles);
        // This frame's mix of the probes, and the range of the probes it mixes.
        var low = array<vec4f, 4>(vec4f(1.0e9), vec4f(1.0e9), vec4f(1.0e9), vec4f(1.0e9));
        var high = array<vec4f, 4>(vec4f(-1.0e9), vec4f(-1.0e9), vec4f(-1.0e9), vec4f(-1.0e9));
        let hasSurfaceProbes = weights.total > 1.0e-4;
        if hasSurfaceProbes {
            found = true;
            for (var channel = 0; channel < 4; channel += 1) {
                var sum = vec4f(0.0);
                for (var i = 0u; i < weights.count; i += 1u) {
                    if weights.probeShares[i] <= 0.0 {
                        continue;
                    }
                    let value = probeCoefficients(weights.weightedProbes[i], channel);
                    sum += value * weights.probeShares[i];
                    low[channel] = min(low[channel], value);
                    high[channel] = max(high[channel], value);
                }
                result[channel] = sum / weights.total;
            }
        } else if weights.fallback >= 0 {
            found = true;
            for (var channel = 0; channel < 4; channel += 1) {
                result[channel] = probeCoefficients(u32(weights.fallback), channel);
            }
        }
        if grid.history.w == 1u {
            // At a viewport edge clamping can repeat the same tile in the bilinear footprint.
            let hasRange = hasSurfaceProbes && weights.count > 1u
                && weights.weightedProbes[0] != weights.weightedProbes[weights.count - 1u];
            result = blendHistory(size, position, prepassNormal, normal, result, low, high, hasSurfaceProbes, hasRange, &found);
        }
    }
    let hasProbeLight = select(0.0, 1.0, found);
    textureStore(depthOutput, pixel, select(vec4f(0.0), vec4f(surface.z, surface.xy, hasProbeLight), drawn));
    for (var channel = 0; channel < 4; channel += 1) {
        textureStore(lightOutput, channelTexel(pixel, channel), result[channel]);
    }
}

// Blends this frame's harmonics with the previous frame's texels around the reprojected position whose stored
// surface agrees, clamped to the range of the probes widened by a share of the light.
fn blendHistory(
    size: vec2i,
    position: vec3f,
    normal: vec3f,
    facingNormal: vec3f,
    current: array<vec4f, 4>,
    low: array<vec4f, 4>,
    high: array<vec4f, 4>,
    hasSurfaceProbes: bool,
    hasRange: bool,
    found: ptr<function, bool>
) -> array<vec4f, 4> {
    var result = current;
    let clip = sky.previousDrawViewProjection * vec4f(position, 1.0);
    if clip.w <= 0.0 {
        return result;
    }
    let uv = clip.xy / clip.w * vec2f(0.5, -0.5) + vec2f(0.5);
    let coordinate = (sky.viewport.xy + uv * sky.viewport.zw) * 0.5 - vec2f(0.5);
    let base = vec2i(floor(coordinate));
    let t = coordinate - floor(coordinate);
    let tolerance = 0.02 * clip.w + 0.02;
    var history = array<vec4f, 4>(vec4f(0.0), vec4f(0.0), vec4f(0.0), vec4f(0.0));
    var total = 0.0;
    for (var i = 0; i < 4; i += 1) {
        let offset = vec2i(i & 1, i >> 1);
        let texel = base + offset;
        if any(texel < vec2i(0)) || any(texel >= size) {
            continue;
        }
        // The same surface: its depth where the point lay, and its normal, so that a crease, whose two sides meet at
        // one depth, does not pass the light of one side to the other.
        let stored = textureLoad(previousDepth, texel, 0);
        if stored.x <= 0.0 || abs(stored.x - clip.w) >= tolerance || dot(decodeNormal(stored.yz), normal) < 0.9 {
            continue;
        }
        // Even a matching surface can carry the default sky if no probe contributed in the previous frame.
        if !hasRange && stored.w < 0.5 {
            continue;
        }
        let weight = abs(1.0 - f32(offset.x) - t.x) * abs(1.0 - f32(offset.y) - t.y) + 1.0e-3;
        for (var channel = 0; channel < 4; channel += 1) {
            history[channel] += textureLoad(previousLight, channelTexel(texel, channel), 0) * weight;
        }
        total += weight;
    }
    if total > 0.0 {
        // Preserve validity through gaps in coverage only while reprojection matches the surface.
        let hasCurrentLight = *found;
        *found = true;
        for (var channel = 0; channel < 4; channel += 1) {
            let reprojected = history[channel] / total;
            let isSky = channel == 3;
            if isSky && !hasCurrentLight {
                result[channel] = reprojected;
                continue;
            }
            if !hasRange && !(isSky && hasSurfaceProbes) {
                // One sample cannot bound the light on a thin receiver. When even the fallback is
                // missing, ease towards the sky instead of flashing to it for a frame.
                result[channel] = mix(reprojected, current[channel], SPARSE_FRAME_WEIGHT);
                continue;
            }
            // The probes move with the screen and share their jitter, so the range is widened by a share of the light,
            // as the probes' own history range is (research.md R6).
            // A lone sky probe supplies both ends of a zero-width range. Allow for
            // jitter in both samples while still clipping genuine lighting changes.
            let skyMargin = select(2.0 * SKY_HISTORY_MARGIN, SKY_HISTORY_MARGIN, hasRange);
            let minimumMargin = select(0.0, skyMargin, isSky);
            let margin = max(abs(current[channel]) * PIXEL_CLAMP_MARGIN, vec4f(minimumMargin));
            let previous = clamp(reprojected, low[channel] - margin, high[channel] + margin);
            var weight = PIXEL_FRAME_WEIGHT;
            if isSky && all(reprojected == previous) {
                // A moving opening can leave the old value within the probe range. Use the evaluated sky change
                // as well, so only small variations receive longer accumulation.
                let lobe = vec4f(0.282095, 0.325735 * facingNormal);
                let oldSky = clamp(dot(previous, lobe), 0.0, 1.0);
                let newSky = clamp(dot(current[channel], lobe), 0.0, 1.0);
                let change = abs(newSky - oldSky);
                weight = mix(SKY_STABLE_FRAME_WEIGHT, PIXEL_FRAME_WEIGHT, smoothstep(1.0 / 255.0, 3.0 / 255.0, change));
            }
            result[channel] = mix(previous, current[channel], weight);
        }
    }
    return result;
}
