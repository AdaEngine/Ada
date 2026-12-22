@if(!ADA_PROBE_EVALUATE) import package::global_illumination_trace_3d::{
    sky, bounced, hitTravel, levelAt, sceneDistance, cachedRadiance, coneSpread, leaveNeighbours, facesNearSurface
};
@if(!ADA_PROBE_EVALUATE) import package::screen_probe_common::{
    ProbeRecord, probeNormal, probeIsValid, probeDecode, probeAtlasOrigin, probeTolerance, PROBE_DIRECTIONS
};
@if(!ADA_PROBE_EVALUATE) import package::screen_probe_previous::{ProbeHistory, probePreviousLight};
@if(ADA_PROBE_EVALUATE) import package::global_illumination_trace_3d::{sky, depthImage, normalImage, worldPosition, decodeNormal};
@if(ADA_PROBE_EVALUATE) import package::screen_probe_common::{
    probeRecords, probeTiles, probeIrradiance, probeIsValid, probeNormal, probePixel, probeSlot,
    PROBE_TILE_HALF
};

// The trace of the screen probes (research.md R4). One workgroup per probe and one invocation per texel of its 8x8
// octahedral map of world directions. The probe's 64 rays go to the texels above its plane, cosine-distributed, and
// each invocation traces one of them as a cone through the scene field: a cone that hits a surface brings back the
// light the surface cache stores there, one that leaves the field sees the sky. A probe with a history guides its
// rays toward the directions that history found bright (research.md R5). A texel stores the mean of its rays:
// the bounced light in rgb, the share that saw the sky in alpha, and the distance to the hit. The spatial filter,
// the temporal pass and the projection to spherical harmonics follow (`screen_probe_filter_3d`,
// `screen_probe_history_3d`).
//
// ADA_PROBE_EVALUATE evaluates the resolved probe light (`screen_probe_resolve_3d`) at every half-resolution pixel for
// the sky visibility and indirect light debug views, with the prepass normal, and marks the probes on the indirect
// light for the screen probe view.

// Cone radius per unit of distance, as Milestone 2's sky cones: a wider cone darkens what it sees through openings
// smaller than its footprint.
const PROBE_CONE: f32 = 0.05;

struct ProbeGrid {
    // x, y: tile columns and rows; z: extra probe budget; w: frame.
    tiles: vec4u,
    // x: 1 when the previous frame's probes are a history of this one; y: 1 when the evaluation marks the probes;
    // z: 1 when the rays follow the history.
    history: vec4u,
}

@group(0) @binding(40) var<uniform> grid: ProbeGrid;
@if(!ADA_PROBE_EVALUATE) @group(0) @binding(41) var<storage, read> probes: array<ProbeRecord>;
@if(!ADA_PROBE_EVALUATE) @group(0) @binding(43) var<storage, read> counters: array<u32, 4>;
@if(!ADA_PROBE_EVALUATE) @group(0) @binding(44) var radianceAtlas: texture_storage_2d<rgba16float, write>;
@if(!ADA_PROBE_EVALUATE) @group(0) @binding(45) var distanceAtlas: texture_storage_2d<r32float, write>;
@if(ADA_PROBE_EVALUATE) @group(0) @binding(47) var skyOutput: texture_storage_2d<rgba16float, write>;
@if(ADA_PROBE_EVALUATE) @group(0) @binding(48) var indirectOutput: texture_storage_2d<rgba16float, write>;
// The resolved probe light: the L1 harmonics of red, green, blue and the sky, a 2x2 block of texels per pixel.
@if(ADA_PROBE_EVALUATE) @group(0) @binding(73) var pixelLight: texture_2d<f32>;

// The cosine-weighted solid angle of each texel above the probe's plane, and the rays the texels receive: how many,
// and the index of the first. Each ray knows its texel and its place among the texel's rays.
@if(!ADA_PROBE_EVALUATE) var<workgroup> texelWeight: array<f32, 64>;
@if(!ADA_PROBE_EVALUATE) var<workgroup> texelRays: array<u32, 64>;
@if(!ADA_PROBE_EVALUATE) var<workgroup> texelFirst: array<u32, 64>;
@if(!ADA_PROBE_EVALUATE) var<workgroup> rayTexel: array<u32, 64>;
@if(!ADA_PROBE_EVALUATE) var<workgroup> rayOrdinal: array<u32, 64>;
@if(!ADA_PROBE_EVALUATE) var<workgroup> rayLight: array<vec4f, 64>;
@if(!ADA_PROBE_EVALUATE) var<workgroup> rayDistance: array<f32, 64>;
// A probe's directions all start at the same point. A negative voxel size marks
// an enclosed origin, where all rays use one cached radiance lookup.
@if(!ADA_PROBE_EVALUATE) var<workgroup> probeStart: vec4f;
@if(!ADA_PROBE_EVALUATE) var<workgroup> probeBlockedLight: vec3f;
// When the probe has history, each dim 2x2 block shares the ray of its first upper texel.
@if(!ADA_PROBE_EVALUATE) var<workgroup> probeGuided: u32;
@if(!ADA_PROBE_EVALUATE) var<workgroup> rayOwner: array<u32, 64>;

// Marks a ray that covers a dim 2x2 block of texels rather than one texel.
const PROBE_BLOCK_RAY: u32 = 0x100u;

// A point in [0, 1)^2 of a texel that changes from frame to frame: the ordinal-th of the texel's rays.
@if(!ADA_PROBE_EVALUATE)
fn jitter(probe: u32, texel: u32, ordinal: u32, count: u32) -> vec2f {
    let n = f32(grid.tiles.w * count + ordinal) + f32((probe * 7919u + texel * 104729u) % 4096u) * 0.25;
    return fract(vec2f(0.5) + n * vec2f(0.7548777, 0.5698403));
}

@if(!ADA_PROBE_EVALUATE)
fn texelDirection(texel: vec2u, offset: vec2f) -> vec3f {
    return probeDecode((vec2f(texel) + offset) / f32(PROBE_DIRECTIONS) * 2.0 - vec2f(1.0));
}

// The solid angle of a texel of the octahedral map: the map's area element over the cube of the distance of the
// octahedron's point from the centre.
@if(!ADA_PROBE_EVALUATE)
fn texelSolidAngle(texel: vec2u) -> f32 {
    let p = (vec2f(texel) + vec2f(0.5)) / f32(PROBE_DIRECTIONS) * 2.0 - vec2f(1.0);
    let point = vec3f(p, 1.0 - abs(p.x) - abs(p.y));
    let folded = select(point, vec3f((vec2f(1.0) - abs(p.yx)) * select(vec2f(-1.0), vec2f(1.0), p >= vec2f(0.0)), point.z), point.z < 0.0);
    let distance = length(folded);
    return 4.0 / f32(PROBE_DIRECTIONS * PROBE_DIRECTIONS) / (distance * distance * distance);
}

// Shares the probe's 64 rays among the texels above its plane: one each, so that no direction is left without
// light, and the rest in proportion to the cosine-weighted solid angle, so that the rays follow a cosine
// distribution as research.md R5 asks of a probe without history. Error diffusion keeps the total at 64.
@if(!ADA_PROBE_EVALUATE)
fn shareRays() {
    var upper = 0u;
    var total = 0.0;
    for (var i = 0u; i < 64u; i += 1u) {
        if texelWeight[i] > 0.0 {
            upper += 1u;
            total += texelWeight[i];
        }
    }
    let spare = f32(64u - min(upper, 64u));
    var carry = 0.0;
    var next = 0u;
    for (var i = 0u; i < 64u; i += 1u) {
        var count = 0u;
        if texelWeight[i] > 0.0 && total > 0.0 {
            let share = spare * texelWeight[i] / total + carry;
            let extra = floor(share + 1.0e-4);
            carry = share - extra;
            count = 1u + u32(extra);
        }
        count = min(count, 64u - next);
        texelFirst[i] = next;
        texelRays[i] = count;
        for (var k = 0u; k < count; k += 1u) {
            rayTexel[next + k] = i;
            rayOrdinal[next + k] = k;
        }
        next += count;
    }
    for (var k = next; k < 64u; k += 1u) {
        rayTexel[k] = 64u;
        rayOrdinal[k] = 0u;
    }
}

// Reduce one value per direction. All lanes participate, even for empty tiles.
@if(!ADA_PROBE_EVALUATE)
var<workgroup> probeSums: array<vec4f, 64>;

@if(!ADA_PROBE_EVALUATE)
fn sumProbe(lane: u32, value: vec4f) -> vec4f {
    probeSums[lane] = value;
    workgroupBarrier();
    for (var stride = 32u; stride > 0u; stride = stride >> 1u) {
        if lane < stride {
            probeSums[lane] += probeSums[lane + stride];
        }
        workgroupBarrier();
    }
    let result = probeSums[0];
    workgroupBarrier();
    return result;
}

// Guided allocation (research.md R5). The relative brightness of bounced light and sky
// separately guides the cosine weights. Keep the 10% floor for rarely lit directions.
@if(!ADA_PROBE_EVALUATE)
fn distributeRays(lane: u32, upper: bool, history: vec4f) {
    let luminance = vec2f(dot(history.rgb, vec3f(0.2126, 0.7152, 0.0722)), history.a);
    let sums = sumProbe(lane, select(vec4f(0.0), vec4f(luminance, 1.0, 0.0), upper));
    let divisor = max(sums.z, 1.0);
    let mean = sums.xy / divisor;
    let relative = select(vec2f(0.0), luminance / max(mean, vec2f(1.0e-5)), mean > vec2f(1.0e-5));
    let importance = select(1.0, relative.x + relative.y, any(mean > vec2f(1.0e-5)));
    let weight = texelWeight[lane] * importance;
    let average = sumProbe(lane, vec4f(weight, 0.0, 0.0, 0.0)).x / divisor;
    let floorWeight = average * 0.1;
    let dimBelow = (average + floorWeight) * 0.25;
    if probeGuided == 1u && upper {
        texelWeight[lane] = weight + floorWeight;
    }
    workgroupBarrier();

    // Each 2x2 block has one writer. A dim block's first upper texel owns the shared ray.
    // The sentinel 64 denotes an independent direction, including the lower hemisphere.
    if probeGuided == 1u && lane < 16u {
        let start = (lane / 4u) * 16u + (lane % 4u) * 2u;
        var count = 0u;
        var owner = 64u;
        var dim = true;
        for (var m = 0u; m < 4u; m += 1u) {
            let member = start + (m >> 1u) * 8u + (m & 1u);
            if rayOwner[member] == 2u {
                count += 1u;
                owner = min(owner, member);
                dim = dim && texelWeight[member] < dimBelow;
            }
        }
        for (var m = 0u; m < 4u; m += 1u) {
            let member = start + (m >> 1u) * 8u + (m & 1u);
            rayOwner[member] = select(64u, owner, dim && count >= 2u && rayOwner[member] == 2u);
        }
    }
    workgroupBarrier();

    // Count base rays and rank independent texels. Lower indices win equal weights.
    if probeGuided == 1u {
        let own = rayOwner[lane];
        let mine = texelWeight[lane];
        var used = 0u;
        var rank = 0u;
        for (var i = 0u; i < 64u; i += 1u) {
            let w = texelWeight[i];
            let independent = rayOwner[i] == 64u && w > 0.0;
            used += select(0u, 1u, independent || rayOwner[i] == i);
            rank += select(0u, 1u, independent && (w > mine || (w == mine && i < lane)));
        }
        // Allocate up to three extra samples per direction, brightest first.
        let spare = 64u - used;
        var count = select(0u, 1u, own == lane);
        if own == 64u && mine > 0.0 {
            count = 1u + min(3u, spare - min(spare, 3u * rank));
        }
        texelRays[lane] = count;
        rayTexel[lane] = 64u;
        rayOrdinal[lane] = 0u;
    } else if lane == 0u {
        shareRays();
    }
    workgroupBarrier();

    if probeGuided == 1u {
        let own = rayOwner[lane];
        // Shared directions use their owner's prefix. Only the owner writes the ray.
        let stop = min(own, lane);
        var first = 0u;
        for (var i = 0u; i < stop; i += 1u) {
            first += texelRays[i];
        }
        texelFirst[lane] = first;
        for (var k = 0u; k < texelRays[lane]; k += 1u) {
            rayTexel[first + k] = lane;
            rayOrdinal[first + k] = select(k, PROBE_BLOCK_RAY, own == lane);
        }
    }
    workgroupBarrier();
    if probeGuided == 1u && rayOwner[lane] < 64u {
        texelRays[lane] = 1u;
    }
    workgroupBarrier();
}

@if(!ADA_PROBE_EVALUATE)
@compute @workgroup_size(8, 8)
fn screen_probe_trace(
    @builtin(workgroup_id) group: vec3u,
    @builtin(local_invocation_id) local: vec3u,
    @builtin(local_invocation_index) lane: u32
) {
    let probe = group.y * 256u + group.x;
    let tileCount = grid.tiles.x * grid.tiles.y;
    let placed = tileCount + min(counters[0], grid.tiles.z);
    var active = probe < placed;
    var record: ProbeRecord;
    if active {
        record = probes[probe];
        active = probeIsValid(record);
    }
    let normal = probeNormal(record);
    let direction = texelDirection(local.xy, vec2f(0.5));
    let facing = dot(direction, normal);
    let upper = active && facing > 0.0;
    texelWeight[lane] = select(0.0, max(facing, 0.01) * texelSolidAngle(local.xy), upper);
    // Before block classification, 2 marks directions above the plane.
    rayOwner[lane] = select(0u, 2u, upper);
    var previous = ProbeHistory(vec4f(0.0), 0.0);
    if active && grid.history.x == 1u && grid.history.z == 1u {
        previous = probePreviousLight(record.position.xyz, normal, probeTolerance(record.position.w), vec2i(local.xy), grid.tiles.xy);
    }
    let followsHistory = previous.weight > 1.0e-4;
    let history = select(vec4f(0.0), previous.light / max(previous.weight, 1.0e-4), followsHistory);
    if lane == 0u {
        // Every texel of a probe finds the same previous probes, so the first decides for all.
        probeGuided = select(0u, 1u, followsHistory);
        if active {
            let position = record.position.xyz;
            let level = max(levelAt(position), 0);
            let voxel = sky.levels[level].w;
            var origin = position + normal * (2.0 * voxel);
            var blocked = false;
            if facesNearSurface(level, position, normal) {
                origin = position + normal * voxel;
                blocked = sceneDistance(level, origin) < 0.5 * voxel;
            } else {
                origin = leaveNeighbours(level, origin, normal);
            }
            if blocked {
                probeBlockedLight = cachedRadiance(level, origin);
            }
            probeStart = vec4f(origin, select(voxel, -voxel, blocked));
        }
    }
    workgroupBarrier();
    distributeRays(lane, upper, history);

    // One ray per invocation.
    var light = vec4f(0.0);
    var distance = 0.0;
    let texelIndex = rayTexel[lane];
    if active && texelIndex < 64u {
        let origin = probeStart.xyz;
        let voxel = abs(probeStart.w);
        if probeStart.w < 0.0 {
            light = vec4f(probeBlockedLight, 0.0);
            distance = voxel;
        } else {
            let texel = vec2u(texelIndex % PROBE_DIRECTIONS, texelIndex / PROBE_DIRECTIONS);
            let centre = texelDirection(texel, vec2f(0.5));
            var rayDirection: vec3f;
            if rayOrdinal[lane] == PROBE_BLOCK_RAY {
                // A ray for a dim block falls anywhere in the block.
                rayDirection = texelDirection(texel / 2u * 2u, jitter(probe, texelIndex, 0u, 1u) * 2.0);
            } else {
                rayDirection = texelDirection(texel, jitter(probe, texelIndex, rayOrdinal[lane], texelRays[texelIndex]));
            }
            // A jittered ray that falls below the plane traces the texel's centre instead.
            rayDirection = select(centre, rayDirection, dot(rayDirection, normal) > 0.0);
            bounced = vec3f(0.0);
            let visible = coneSpread(origin, rayDirection, voxel, PROBE_CONE);
            light = vec4f(bounced, visible);
            distance = hitTravel;
        }
    }
    rayLight[lane] = light;
    rayDistance[lane] = distance;
    workgroupBarrier();

    // Each texel averages its rays.
    var texelLight = vec4f(0.0);
    var texelDistance = 0.0;
    let count = texelRays[lane];
    for (var k = 0u; k < count; k += 1u) {
        texelLight += rayLight[texelFirst[lane] + k];
        texelDistance += rayDistance[texelFirst[lane] + k];
    }
    if count > 0u {
        texelLight /= f32(count);
        texelDistance /= f32(count);
    }
    if active {
        let texel = probeAtlasOrigin(probe) + vec2i(local.xy);
        textureStore(radianceAtlas, texel, texelLight);
        textureStore(distanceAtlas, texel, vec4f(texelDistance, 0.0, 0.0, 0.0));
    }
}

@if(ADA_PROBE_EVALUATE)
@compute @workgroup_size(8, 8)
fn screen_probe_trace(@builtin(global_invocation_id) id: vec3u) {
    let size = vec2i(textureDimensions(depthImage));
    let pixel = vec2i(id.xy);
    if any(pixel >= size) {
        return;
    }
    let depth = textureLoad(depthImage, pixel, 0).x;
    let prepass = textureLoad(normalImage, pixel, 0);
    if depth >= 1.0 || prepass.z <= 0.0 {
        textureStore(skyOutput, pixel, vec4f(1.0, 1.0e6, 0.0, 0.0));
        textureStore(indirectOutput, pixel, vec4f(0.0, 0.0, 0.0, 1.0));
        return;
    }
    let position = worldPosition(pixel, depth);
    var normal = decodeNormal(prepass.xy);
    if dot(normal, sky.camera.xyz - position) < 0.0 {
        normal = -normal;
    }
    let tiles = (vec2u(size) + vec2u(PROBE_TILE_HALF - 1u)) / PROBE_TILE_HALF;
    var light = vec4f(0.0);
    for (var channel = 0; channel < 4; channel += 1) {
        let coefficients = textureLoad(pixelLight, pixel * 2 + vec2i(channel & 1, channel >> 1), 0);
        light[channel] = max(0.282095 * coefficients.x + 0.325735 * dot(coefficients.yzw, normal), 0.0);
    }
    light.a = min(light.a, 1.0);
    textureStore(skyOutput, pixel, vec4f(light.a, length(sky.camera.xyz - position), 0.0, 0.0));
    var indirect = light.rgb;
    if grid.history.y == 1u {
        indirect = markProbes(pixel, tiles, light.rgb * 0.5);
    }
    textureStore(indirectOutput, pixel, vec4f(indirect, 1.0));
}

// The screen probe view: a regular probe is a square of 5x5 half-resolution pixels and an extra probe a diamond, so
// that the two differ in shape and not only in colour. Each has a bright outline and is filled with the light it
// gathered around its own normal; between them the image shows the indirect light, dimmed.
@if(ADA_PROBE_EVALUATE)
fn markProbes(pixel: vec2i, tiles: vec2u, background: vec3f) -> vec3f {
    let tile = pixel / i32(PROBE_TILE_HALF);
    let last = vec2i(tiles) - vec2i(1);
    let tileCount = tiles.x * tiles.y;
    for (var y = -1; y <= 1; y += 1) {
        for (var x = -1; x <= 1; x += 1) {
            let around = tile + vec2i(x, y);
            if any(around < vec2i(0)) || any(around > last) {
                continue;
            }
            let tileIndex = u32(around.y) * tiles.x + u32(around.x);
            let extras = probeTiles[tileIndex];
            for (var k = 0u; k <= min(extras.x, 4u); k += 1u) {
                let probe = select(tileIndex, tileCount + probeSlot(extras, max(k, 1u) - 1u), k > 0u);
                let record = probeRecords[probe];
                if !probeIsValid(record) {
                    continue;
                }
                let offset = abs(pixel - probePixel(record));
                // Chebyshev distance for the square, Manhattan distance for the diamond.
                let reach = select(max(offset.x, offset.y), offset.x + offset.y, k > 0u);
                let edge = select(2, 3, k > 0u);
                if reach == edge {
                    return vec3f(1000.0);
                }
                if reach < edge {
                    return probeIrradiance(probe, probeNormal(record)).rgb;
                }
            }
        }
    }
    return background;
}
