import package::screen_probe_common::{
    ProbeRecord, probeNormal, probeIsValid, probePixel, probeSlot, probeTolerance, probeAtlasOrigin,
    PROBE_TILE_HALF, PROBE_DIRECTIONS, PROBE_ATLAS_ROW, probeDecode
};
import package::screen_probe_previous::{probeAgreement, probePreviousLight};

// The temporal pass of the screen probes (research.md R6, R13), and their projection to L1 spherical harmonics. One
// workgroup per probe, one invocation per texel. The history of the probe comes from the previous probes around its
// reprojected position (`screen_probe_previous`). The history is clamped to the range that this frame traced for the same
// texel among the probes of the surrounding 3x3 tiles, widened by 10%, and blended with this frame's filtered light.
// The range comes from the traced light rather than the filtered one: filtered neighbours share most of their rays,
// so their range is narrow, and a sky opening or a sun patch that few rays find would be clamped away in every frame
// that misses it, darkening the result. A probe that no
// previous probe matches starts again from this frame and counts as a rejection (FR-312).

// The share of this frame in the blended light.
const FRAME_WEIGHT: f32 = 0.2;

struct ProbeGrid {
    // x, y: tile columns and rows; z: extra probe budget; w: frame.
    tiles: vec4u,
    // x: 1 when the previous frame's probes are a history of this one.
    history: vec4u,
}

@group(0) @binding(40) var<uniform> grid: ProbeGrid;
@group(0) @binding(41) var<storage, read> probes: array<ProbeRecord>;
@group(0) @binding(42) var<storage, read> tileRecords: array<vec4u>;
// x: extra probes claimed; y: probes whose history was rejected; z: valid probes.
@group(0) @binding(43) var<storage, read_write> counters: array<atomic<u32>, 4>;
@group(0) @binding(46) var harmonicsAtlas: texture_storage_2d<rgba16float, write>;
@group(0) @binding(49) var radianceAtlas: texture_2d<f32>;
@group(0) @binding(51) var filteredAtlas: texture_2d<f32>;
@group(0) @binding(55) var historyOutput: texture_storage_2d<rgba16float, write>;

var<workgroup> projected: array<array<vec4f, 4>, 64>;

fn tileOf(probe: u32, record: ProbeRecord) -> vec2i {
    let tileCount = grid.tiles.x * grid.tiles.y;
    if probe < tileCount {
        return vec2i(i32(probe % grid.tiles.x), i32(probe / grid.tiles.x));
    }
    return probePixel(record) / i32(PROBE_TILE_HALF);
}

@compute @workgroup_size(8, 8)
fn screen_probe_history(
    @builtin(workgroup_id) group: vec3u,
    @builtin(local_invocation_id) local: vec3u,
    @builtin(local_invocation_index) lane: u32
) {
    let probe = group.y * 256u + group.x;
    let tileCount = grid.tiles.x * grid.tiles.y;
    let placed = tileCount + min(atomicLoad(&counters[0]), grid.tiles.z);
    var active = probe < placed;
    var record: ProbeRecord;
    if active {
        record = probes[probe];
        active = probeIsValid(record);
    }
    let normal = probeNormal(record);
    let position = record.position.xyz;
    let tolerance = probeTolerance(record.position.w);
    let direction = probeDecode((vec2f(local.xy) + vec2f(0.5)) / f32(PROBE_DIRECTIONS) * 2.0 - vec2f(1.0));
    let texel = probeAtlasOrigin(probe) + vec2i(local.xy);
    var light = vec4f(0.0);
    var rejected = true;
    if active {
        light = textureLoad(filteredAtlas, texel, 0);
        // The range of this texel among the current probes around this one.
        let traced = textureLoad(radianceAtlas, texel, 0);
        var low = min(light, traced);
        var high = max(light, traced);
        let tile = tileOf(probe, record);
        let last = vec2i(grid.tiles.xy) - vec2i(1);
        for (var y = -1; y <= 1; y += 1) {
            for (var x = -1; x <= 1; x += 1) {
                let neighbourTile = tile + vec2i(x, y);
                if any(neighbourTile < vec2i(0)) || any(neighbourTile > last) {
                    continue;
                }
                let tileIndex = u32(neighbourTile.y) * grid.tiles.x + u32(neighbourTile.x);
                let extras = tileRecords[tileIndex];
                for (var k = 0u; k <= min(extras.x, 4u); k += 1u) {
                    let neighbour = select(tileIndex, tileCount + probeSlot(extras, max(k, 1u) - 1u), k > 0u);
                    if probeAgreement(probes[neighbour], position, normal, tolerance) > 0.0 {
                        let value = textureLoad(radianceAtlas, probeAtlasOrigin(neighbour) + vec2i(local.xy), 0);
                        low = min(low, value);
                        high = max(high, value);
                    }
                }
            }
        }
        let margin = (high - low) * 0.1;
        low -= margin;
        high += margin;

        // The history: the previous probes around the reprojected position.
        if grid.history.x == 1u {
            let previous = probePreviousLight(position, normal, tolerance, vec2i(local.xy), grid.tiles.xy);
            if previous.weight > 1.0e-4 {
                rejected = false;
                light = mix(clamp(previous.light / previous.weight, low, high), light, FRAME_WEIGHT);
            }
        }
        textureStore(historyOutput, texel, light);
    }

    // Project the map to L1 harmonics: each texel adds its light times its solid angle and the basis.
    let p = (vec2f(local.xy) + vec2f(0.5)) / f32(PROBE_DIRECTIONS) * 2.0 - vec2f(1.0);
    let point = vec3f(p, 1.0 - abs(p.x) - abs(p.y));
    let folded = select(point, vec3f((vec2f(1.0) - abs(p.yx)) * select(vec2f(-1.0), vec2f(1.0), p >= vec2f(0.0)), point.z), point.z < 0.0);
    let reach = length(folded);
    let solidAngle = 4.0 / f32(PROBE_DIRECTIONS * PROBE_DIRECTIONS) / (reach * reach * reach);
    let basis = vec4f(0.282095, 0.488603 * direction) * solidAngle;
    projected[lane] = array<vec4f, 4>(basis * light.r, basis * light.g, basis * light.b, basis * light.a);
    workgroupBarrier();
    if active && lane == 0u {
        var sum = array<vec4f, 4>(vec4f(0.0), vec4f(0.0), vec4f(0.0), vec4f(0.0));
        for (var i = 0; i < 64; i += 1) {
            for (var channel = 0; channel < 4; channel += 1) {
                sum[channel] += projected[i][channel];
            }
        }
        let origin = vec2i(i32((probe % PROBE_ATLAS_ROW) * 4u), i32(probe / PROBE_ATLAS_ROW));
        for (var channel = 0; channel < 4; channel += 1) {
            textureStore(harmonicsAtlas, origin + vec2i(channel, 0), sum[channel]);
        }
        if rejected {
            atomicAdd(&counters[1], 1u);
        }
    }
}
