// The screen probes of dynamic global illumination (specification 014): their records, the octahedral layout of their
// light, and their evaluation at a surface with the weights of research.md R7. The probe passes import the records
// and helpers; the main pass and the debug views import `screenProbeLight`, which reads the bindings below.

// Render pixels per tile side, and half-resolution pixels.
const PROBE_TILE: f32 = 16.0;
const PROBE_TILE_HALF: u32 = 8u;
// Probes per row of the atlases; texels per probe side in the light atlases.
const PROBE_ATLAS_ROW: u32 = 128u;
const PROBE_DIRECTIONS: u32 = 8u;
const PROBE_VALID: u32 = 1u;
const PROBE_REGULAR: u32 = 2u;
const PROBE_EXTRA: u32 = 4u;
// The L0 coefficient of a whole visible sky: its irradiance over pi is 1.
const PROBE_SKY_ONLY: f32 = 3.5449077;
// A sub-tile whose centre gets less interpolation weight than this from the regular probes places an extra probe.
const PROBE_EXTRA_THRESHOLD: f32 = 0.05;

struct ProbeRecord {
    // xyz: world position; w: view depth.
    position: vec4f,
    // x: octahedral normal as two halves; y: half-resolution pixel, x in the low 16 bits; z: flags; w: unused.
    data: vec4u,
}

@group(0) @binding(65) var<storage, read> probeRecords: array<ProbeRecord>;
// x: extra probes of the tile; y: 1 when the regular probe is valid; z, w: the extra probes' slots, two per word.
@group(0) @binding(66) var<storage, read> probeTiles: array<vec4u>;
// Four texels per probe: the L1 harmonics of red, green, blue and the visible sky, each (L0, L1x, L1y, L1z).
@group(0) @binding(67) var probeHarmonics: texture_2d<f32>;

fn probeDecode(encoded: vec2f) -> vec3f {
    var normal = vec3f(encoded, 1.0 - abs(encoded.x) - abs(encoded.y));
    if normal.z < 0.0 {
        normal = vec3f((vec2f(1.0) - abs(encoded.yx)) * select(vec2f(-1.0), vec2f(1.0), encoded >= vec2f(0.0)), normal.z);
    }
    return normalize(normal);
}

fn probeEncode(normal: vec3f) -> vec2f {
    let folded = normal.xy / (abs(normal.x) + abs(normal.y) + abs(normal.z));
    if normal.z >= 0.0 {
        return folded;
    }
    return (vec2f(1.0) - abs(folded.yx)) * select(vec2f(-1.0), vec2f(1.0), folded >= vec2f(0.0));
}

fn probeNormal(record: ProbeRecord) -> vec3f {
    return probeDecode(unpack2x16float(record.data.x));
}

fn probePixel(record: ProbeRecord) -> vec2i {
    return vec2i(i32(record.data.y & 0xffffu), i32(record.data.y >> 16u));
}

fn probeIsValid(record: ProbeRecord) -> bool {
    return (record.data.z & PROBE_VALID) != 0u;
}

// The distance from a probe's plane within which a surface counts as the probe's own: 2% of the view depth and 2 cm.
fn probeTolerance(viewDepth: f32) -> f32 {
    return 0.02 * viewDepth + 0.02;
}

// R7: zero beyond the probe's plane tolerance; the agreement of the normals squared.
fn probeSurfaceWeight(record: ProbeRecord, position: vec3f, normal: vec3f, viewDepth: f32) -> f32 {
    if !probeIsValid(record) {
        return 0.0;
    }
    let probeNormalValue = probeNormal(record);
    let tolerance = probeTolerance(viewDepth);
    let plane = abs(dot(position - record.position.xyz, probeNormalValue));
    if plane >= tolerance {
        return 0.0;
    }
    let facing = max(dot(probeNormalValue, normal), 0.0);
    return (1.0 - plane / tolerance) * facing * facing;
}

// The bilinear weight of the regular probe of a tile at a render pixel, and the tile.
fn probeTileCoordinate(pixel: vec2f) -> vec2f {
    return pixel / PROBE_TILE - vec2f(0.5);
}

fn probeSlot(tile: vec4u, index: u32) -> u32 {
    let word = select(tile.w, tile.z, index < 2u);
    return (word >> (16u * (index & 1u))) & 0xffffu;
}

fn probeAtlasOrigin(probe: u32) -> vec2i {
    return vec2i(i32((probe % PROBE_ATLAS_ROW) * PROBE_DIRECTIONS), i32((probe / PROBE_ATLAS_ROW) * PROBE_DIRECTIONS));
}

// The L1 harmonics of one channel of a probe: red, green, blue or the sky, as (L0, L1x, L1y, L1z).
fn probeCoefficients(probe: u32, channel: i32) -> vec4f {
    let origin = vec2i(i32((probe % PROBE_ATLAS_ROW) * 4u), i32(probe / PROBE_ATLAS_ROW));
    return textureLoad(probeHarmonics, origin + vec2i(channel, 0), 0);
}

// The irradiance of a probe's harmonics around a direction, divided by pi: rgb the bounced light, alpha the visible sky.
fn probeIrradiance(probe: u32, direction: vec3f) -> vec4f {
    let origin = vec2i(i32((probe % PROBE_ATLAS_ROW) * 4u), i32(probe / PROBE_ATLAS_ROW));
    var result = vec4f(0.0);
    for (var channel = 0; channel < 4; channel += 1) {
        let coefficients = textureLoad(probeHarmonics, origin + vec2i(channel, 0), 0);
        // The cosine lobe convolved with L1: pi Y0 L0 and 2 pi / 3 Y1 L1, over pi.
        result[channel] = max(0.282095 * coefficients.x + 0.325735 * dot(coefficients.yzw, direction), 0.0);
    }
    return vec4f(result.rgb, min(result.a, 1.0));
}

// The sky a probe's harmonics see around a direction, as `probeIrradiance(probe, direction).a`.
fn probeSky(probe: u32, direction: vec3f) -> f32 {
    let origin = vec2i(i32((probe % PROBE_ATLAS_ROW) * 4u), i32(probe / PROBE_ATLAS_ROW));
    let coefficients = textureLoad(probeHarmonics, origin + vec2i(3, 0), 0);
    return min(max(0.282095 * coefficients.x + 0.325735 * dot(coefficients.yzw, direction), 0.0), 1.0);
}

// The probes that light a surface and their R7 weights: at most the four regular probes around the pixel and the
// four extra probes of its tile, or, when none passes, a fallback probe.
struct ScreenProbeWeights {
    weightedProbes: array<u32, 8>,
    probeShares: array<f32, 8>,
    count: u32,
    total: f32,
    fallback: i32,
}

// Weighs the probes at a surface. `pixel` is in render pixels; `tiles` the tile columns and rows. The four regular
// probes around the pixel and the extra probes of its tile are weighted by R7. When none passes, the fallback is the
// probe nearest the pixel's plane among those in front of it or on its plane; with none, -1.
fn screenProbeWeights(pixel: vec2f, position: vec3f, normal: vec3f, viewDepth: f32, tiles: vec2u) -> ScreenProbeWeights {
    var result: ScreenProbeWeights;
    result.count = 0u;
    result.total = 0.0;
    result.fallback = -1;
    let tileCount = tiles.x * tiles.y;
    let coordinate = probeTileCoordinate(pixel);
    let base = vec2i(floor(coordinate));
    let t = coordinate - floor(coordinate);
    let last = vec2i(tiles) - vec2i(1);
    let tolerance = probeTolerance(viewDepth);
    var fallbackPlane = 1.0e9;
    for (var i = 0; i < 4; i += 1) {
        let offset = vec2i(i & 1, i >> 1);
        let tile = clamp(base + offset, vec2i(0), last);
        let index = u32(tile.y) * tiles.x + u32(tile.x);
        let record = probeRecords[index];
        if !probeIsValid(record) {
            continue;
        }
        let bilinear = abs(1.0 - f32(offset.x) - t.x) * abs(1.0 - f32(offset.y) - t.y);
        let weight = bilinear * probeSurfaceWeight(record, position, normal, viewDepth);
        if weight > 0.0 {
            result.weightedProbes[result.count] = index;
            result.probeShares[result.count] = weight;
            result.count += 1u;
            result.total += weight;
        }
        let plane = abs(dot(position - record.position.xyz, probeNormal(record)));
        if (record.position.w < viewDepth || plane < 4.0 * tolerance) && plane < fallbackPlane {
            result.fallback = i32(index);
            fallbackPlane = plane;
        }
    }
    let own = clamp(vec2i(pixel / PROBE_TILE), vec2i(0), last);
    let tile = probeTiles[u32(own.y) * tiles.x + u32(own.x)];
    for (var k = 0u; k < min(tile.x, 4u); k += 1u) {
        let index = tileCount + probeSlot(tile, k);
        let record = probeRecords[index];
        if !probeIsValid(record) {
            continue;
        }
        let distance = length(pixel - (vec2f(probePixel(record)) * 2.0 + vec2f(1.0))) / PROBE_TILE;
        let weight = max(1.0 - distance, 0.1) * probeSurfaceWeight(record, position, normal, viewDepth);
        if weight > 0.0 {
            result.weightedProbes[result.count] = index;
            result.probeShares[result.count] = weight;
            result.count += 1u;
            result.total += weight;
        }
        let plane = abs(dot(position - record.position.xyz, probeNormal(record)));
        if (record.position.w < viewDepth || plane < 4.0 * tolerance) && plane < fallbackPlane {
            result.fallback = i32(index);
            fallbackPlane = plane;
        }
    }
    return result;
}

// The weighted probe light around a direction: rgb the bounced light, alpha the visible sky, as irradiance over pi.
// With no probe at all, the whole sky and no bounced light, as beyond the field.
fn screenProbeIrradiance(weights: ScreenProbeWeights, direction: vec3f) -> vec4f {
    if weights.total > 1.0e-4 {
        var sum = vec4f(0.0);
        for (var i = 0u; i < weights.count; i += 1u) {
            sum += probeIrradiance(weights.weightedProbes[i], direction) * weights.probeShares[i];
        }
        return sum / weights.total;
    }
    if weights.fallback >= 0 {
        return probeIrradiance(u32(weights.fallback), direction);
    }
    return vec4f(0.0, 0.0, 0.0, 1.0);
}

// The alpha of `screenProbeIrradiance`, reading only the sky channel of each probe.
fn screenProbeSky(weights: ScreenProbeWeights, direction: vec3f) -> f32 {
    if weights.total > 1.0e-4 {
        var sum = 0.0;
        for (var i = 0u; i < weights.count; i += 1u) {
            sum += probeSky(weights.weightedProbes[i], direction) * weights.probeShares[i];
        }
        return sum / weights.total;
    }
    if weights.fallback >= 0 {
        return probeSky(u32(weights.fallback), direction);
    }
    return 1.0;
}

// The probe light at a surface: rgb the bounced light, alpha the visible sky, both as irradiance over pi around the
// shading normal. See `screenProbeWeights` for the probes it uses.
fn screenProbeLight(pixel: vec2f, position: vec3f, normal: vec3f, shadingNormal: vec3f, viewDepth: f32, tiles: vec2u) -> vec4f {
    return screenProbeIrradiance(screenProbeWeights(pixel, position, normal, viewDepth, tiles), shadingNormal);
}
