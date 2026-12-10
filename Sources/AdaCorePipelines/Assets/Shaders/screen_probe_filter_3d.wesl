import package::screen_probe_common::{
    ProbeRecord, probeNormal, probeIsValid, probePixel, probeSlot, probeTolerance, probeAtlasOrigin, PROBE_TILE_HALF,
    PROBE_DIRECTIONS, probeDecode
};

// The spatial filter of the screen probes (research.md R6). One workgroup per probe and one invocation per texel of
// its map: the texel is averaged with the same texel of the probes of the surrounding tiles, regular and extra: its
// bounced light over 3x3 tiles, its sky over 5x5. Every probe settles on a small error of its own in the sky it sees,
// from where its rays sample the scene field, and over 3x3 tiles those errors still show as blotches of a tile or two
// on open ground. The bounced light keeps the narrower reach, where the guided rays of each probe pay off.
// A neighbour counts when it lies on this probe's plane, faces the same way, and the point its ray hit, seen from
// this probe, lies within the texel's cone, so that a neighbour on the other side of a wall does not leak light.

// The cosine of the widest angle between a texel's direction and a neighbour's hit seen from this probe.
const TEXEL_CONE_COSINE: f32 = 0.94;

struct ProbeGrid {
    // x, y: tile columns and rows; z: extra probe budget; w: frame.
    tiles: vec4u,
    // x: 1 when the previous frame's probes are a history of this one.
    history: vec4u,
}

@group(0) @binding(40) var<uniform> grid: ProbeGrid;
@group(0) @binding(41) var<storage, read> probes: array<ProbeRecord>;
@group(0) @binding(42) var<storage, read> tileRecords: array<vec4u>;
@group(0) @binding(43) var<storage, read> counters: array<u32, 4>;
@group(0) @binding(49) var radianceAtlas: texture_2d<f32>;
@group(0) @binding(50) var distanceAtlas: texture_2d<f32>;
@group(0) @binding(51) var filteredAtlas: texture_storage_2d<rgba16float, write>;

// The tile a probe belongs to: its own for a regular probe, the tile of its pixel for an extra one.
fn tileOf(probe: u32, record: ProbeRecord) -> vec2i {
    let tileCount = grid.tiles.x * grid.tiles.y;
    if probe < tileCount {
        return vec2i(i32(probe % grid.tiles.x), i32(probe / grid.tiles.x));
    }
    return probePixel(record) / i32(PROBE_TILE_HALF);
}

@compute @workgroup_size(8, 8)
fn screen_probe_filter(
    @builtin(workgroup_id) group: vec3u,
    @builtin(local_invocation_id) local: vec3u
) {
    let probe = group.y * 256u + group.x;
    let tileCount = grid.tiles.x * grid.tiles.y;
    if probe >= tileCount + min(counters[0], grid.tiles.z) {
        return;
    }
    let record = probes[probe];
    if !probeIsValid(record) {
        return;
    }
    let normal = probeNormal(record);
    let position = record.position.xyz;
    let direction = probeDecode((vec2f(local.xy) + vec2f(0.5)) / f32(PROBE_DIRECTIONS) * 2.0 - vec2f(1.0));
    let texel = probeAtlasOrigin(probe) + vec2i(local.xy);
    let own = textureLoad(radianceAtlas, texel, 0);
    if dot(direction, normal) <= 0.0 {
        textureStore(filteredAtlas, texel, own);
        return;
    }
    let tolerance = probeTolerance(record.position.w);
    let tile = tileOf(probe, record);
    let last = vec2i(grid.tiles.xy) - vec2i(1);
    var sum = own;
    var total = 1.0;
    var skySum = own.a;
    var skyTotal = 1.0;
    for (var y = -2; y <= 2; y += 1) {
        for (var x = -2; x <= 2; x += 1) {
            let neighbourTile = tile + vec2i(x, y);
            if any(neighbourTile < vec2i(0)) || any(neighbourTile > last) {
                continue;
            }
            let tileIndex = u32(neighbourTile.y) * grid.tiles.x + u32(neighbourTile.x);
            let extras = tileRecords[tileIndex];
            // The regular probe of the tile, then its extra probes.
            for (var k = 0u; k <= min(extras.x, 4u); k += 1u) {
                var neighbour = tileIndex;
                if k > 0u {
                    neighbour = tileCount + probeSlot(extras, k - 1u);
                }
                if neighbour == probe {
                    continue;
                }
                let other = probes[neighbour];
                if !probeIsValid(other) {
                    continue;
                }
                let otherNormal = probeNormal(other);
                let plane = abs(dot(other.position.xyz - position, normal));
                let facing = max(dot(otherNormal, normal), 0.0);
                if plane >= tolerance || facing <= 0.0 || dot(direction, otherNormal) <= 0.0 {
                    continue;
                }
                let otherTexel = probeAtlasOrigin(neighbour) + vec2i(local.xy);
                let travel = textureLoad(distanceAtlas, otherTexel, 0).x;
                let seen = other.position.xyz + direction * travel - position;
                // A texel without rays has no hit to check.
                if travel <= 0.0 || dot(seen, seen) < 1.0e-8 || dot(normalize(seen), direction) < TEXEL_CONE_COSINE {
                    continue;
                }
                let weight = facing * facing * facing * facing;
                let value = textureLoad(radianceAtlas, otherTexel, 0);
                skySum += value.a * weight;
                skyTotal += weight;
                if abs(x) <= 1 && abs(y) <= 1 {
                    sum += value * weight;
                    total += weight;
                }
            }
        }
    }
    textureStore(filteredAtlas, texel, vec4f(sum.rgb / total, skySum / skyTotal));
}
