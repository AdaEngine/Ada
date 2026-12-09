import package::global_illumination_trace_3d::{sky, depthImage, normalImage, worldPosition, levelAt, decodeNormal};
import package::screen_probe_common::{
    ProbeRecord, probeEncode, probeSurfaceWeight, probeTileCoordinate, PROBE_TILE_HALF, PROBE_VALID, PROBE_REGULAR,
    PROBE_EXTRA, PROBE_EXTRA_THRESHOLD
};

// Places the screen probes of a view (research.md R3). One workgroup per tile of 8x8 half-resolution pixels.
// The default variant places the regular probe of each tile on its valid pixel nearest the centre, with an offset
// that cycles through the central 2x2 pixels from frame to frame. ADA_EXTRA_PROBES runs after it: each quarter of
// a tile whose centre the regular probes around it do not cover claims an extra probe from the view's budget.

struct ProbeGrid {
    // x, y: tile columns and rows; z: extra probe budget; w: frame.
    tiles: vec4u,
    // x: 1 when the previous frame's probes are a history of this one.
    history: vec4u,
}

@group(0) @binding(40) var<uniform> grid: ProbeGrid;
@group(0) @binding(41) var<storage, read_write> probes: array<ProbeRecord>;
@group(0) @binding(42) var<storage, read_write> tileRecords: array<vec4u>;
// x: extra probes claimed; y: probes whose history was rejected; z: valid probes.
@group(0) @binding(43) var<storage, read_write> counters: array<atomic<u32>, 4>;

var<workgroup> best: atomic<u32>;
var<workgroup> extraCount: atomic<u32>;
var<workgroup> extraSlots: array<u32, 4>;

struct Surface {
    valid: bool,
    position: vec3f,
    normal: vec3f,
    viewDepth: f32,
}

// A pixel that can hold a probe: the prepass drew a surface there, inside the field's range.
fn surfaceAt(pixel: vec2i) -> Surface {
    var surface: Surface;
    surface.valid = false;
    let size = vec2i(textureDimensions(depthImage));
    if any(pixel >= size) {
        return surface;
    }
    let depth = textureLoad(depthImage, pixel, 0).x;
    let prepass = textureLoad(normalImage, pixel, 0);
    if depth >= 1.0 || prepass.z <= 0.0 {
        return surface;
    }
    surface.position = worldPosition(pixel, depth);
    surface.viewDepth = prepass.z;
    var normal = decodeNormal(prepass.xy);
    if dot(normal, sky.camera.xyz - surface.position) < 0.0 {
        normal = -normal;
    }
    surface.normal = normal;
    surface.valid = levelAt(surface.position) >= 0;
    return surface;
}

fn makeRecord(surface: Surface, pixel: vec2i, flags: u32) -> ProbeRecord {
    return ProbeRecord(
        vec4f(surface.position, surface.viewDepth),
        vec4u(pack2x16float(probeEncode(surface.normal)), u32(pixel.x) | (u32(pixel.y) << 16u), flags, 0u)
    );
}

@if(!ADA_EXTRA_PROBES)
@compute @workgroup_size(8, 8)
fn screen_probe_place(
    @builtin(workgroup_id) group: vec3u,
    @builtin(local_invocation_id) local: vec3u,
    @builtin(local_invocation_index) lane: u32
) {
    if any(group.xy >= grid.tiles.xy) {
        return;
    }
    let index = group.y * grid.tiles.x + group.x;
    if lane == 0u {
        atomicStore(&best, 0xffffffffu);
    }
    workgroupBarrier();
    let pixel = vec2i(group.xy * PROBE_TILE_HALF + local.xy);
    let surface = surfaceAt(pixel);
    let frame = grid.tiles.w;
    let aim = vec2i(3 + i32(frame & 1u), 3 + i32((frame >> 1u) & 1u));
    if surface.valid {
        let offset = vec2i(local.xy) - aim;
        atomicMin(&best, (u32(offset.x * offset.x + offset.y * offset.y) << 8u) | lane);
    }
    workgroupBarrier();
    let chosen = atomicLoad(&best);
    if chosen == 0xffffffffu {
        if lane == 0u {
            probes[index] = ProbeRecord(vec4f(0.0), vec4u(0u));
            tileRecords[index] = vec4u(0u);
        }
        return;
    }
    if lane == (chosen & 0xffu) {
        probes[index] = makeRecord(surface, pixel, PROBE_VALID | PROBE_REGULAR);
        tileRecords[index] = vec4u(0u, 1u, 0u, 0u);
        atomicAdd(&counters[2], 1u);
    }
}

@if(ADA_EXTRA_PROBES)
@compute @workgroup_size(4)
fn screen_probe_place(@builtin(workgroup_id) group: vec3u, @builtin(local_invocation_index) lane: u32) {
    if any(group.xy >= grid.tiles.xy) {
        return;
    }
    let index = group.y * grid.tiles.x + group.x;
    if lane == 0u {
        atomicStore(&extraCount, 0u);
    }
    workgroupBarrier();
    let quarter = vec2i(i32(lane & 1u), i32(lane >> 1u));
    let pixel = vec2i(group.xy * PROBE_TILE_HALF) + quarter * 4 + vec2i(2);
    let surface = surfaceAt(pixel);
    if surface.valid {
        // The weight the main pass would give this pixel from the regular probes around it.
        let renderPixel = vec2f(pixel) * 2.0 + vec2f(1.0);
        let coordinate = probeTileCoordinate(renderPixel);
        let base = vec2i(floor(coordinate));
        let t = coordinate - floor(coordinate);
        let last = vec2i(grid.tiles.xy) - vec2i(1);
        var total = 0.0;
        for (var i = 0; i < 4; i += 1) {
            let offset = vec2i(i & 1, i >> 1);
            let tile = clamp(base + offset, vec2i(0), last);
            let neighbour = probes[u32(tile.y) * grid.tiles.x + u32(tile.x)];
            let bilinear = abs(1.0 - f32(offset.x) - t.x) * abs(1.0 - f32(offset.y) - t.y);
            total += bilinear * probeSurfaceWeight(neighbour, surface.position, surface.normal, surface.viewDepth);
        }
        if total < PROBE_EXTRA_THRESHOLD {
            let slot = atomicAdd(&counters[0], 1u);
            if slot < grid.tiles.z {
                probes[grid.tiles.x * grid.tiles.y + slot] = makeRecord(surface, pixel, PROBE_VALID | PROBE_EXTRA);
                extraSlots[atomicAdd(&extraCount, 1u)] = slot;
                atomicAdd(&counters[2], 1u);
            }
        }
    }
    workgroupBarrier();
    if lane == 0u {
        let count = atomicLoad(&extraCount);
        var tile = tileRecords[index];
        tile.x = count;
        tile.z = select(0u, extraSlots[0], count > 0u) | (select(0u, extraSlots[1], count > 1u) << 16u);
        tile.w = select(0u, extraSlots[2], count > 2u) | (select(0u, extraSlots[3], count > 3u) << 16u);
        tileRecords[index] = tile;
    }
}
