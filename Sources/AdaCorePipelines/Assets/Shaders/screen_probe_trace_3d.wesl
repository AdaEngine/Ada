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
// Guided rays: 1 when the probe has a history to follow, the texels of dim 2x2 blocks that share one ray, each
// texel's place by weight among those that trace their own rays, and the rays left after one per texel and block.
@if(!ADA_PROBE_EVALUATE) var<workgroup> probeGuided: u32;
@if(!ADA_PROBE_EVALUATE) var<workgroup> texelDim: array<u32, 64>;
@if(!ADA_PROBE_EVALUATE) var<workgroup> texelRank: array<u32, 64>;
@if(!ADA_PROBE_EVALUATE) var<workgroup> spareRays: u32;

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

// research.md R5, first step: the weight of each texel above the plane is the luminance of its history times its
// cosine-weighted solid angle, plus 10% of the mean so that no direction starves. Bounced light and sky are each
// measured against their mean over the probe, so that neither hides the other. A 2x2 block whose texels all weigh
// less than a quarter of the mean traces one ray for the block; the rays it frees, and those that remain after one
// per texel, go to the brightest texels.
@if(!ADA_PROBE_EVALUATE)
fn weighRays() {
    var upper = 0.0;
    var bounceSum = 0.0;
    var skySum = 0.0;
    for (var i = 0u; i < 64u; i += 1u) {
        if texelDim[i] == 2u {
            upper += 1.0;
            bounceSum += dot(rayLight[i].rgb, vec3f(0.2126, 0.7152, 0.0722));
            skySum += rayLight[i].a;
        }
    }
    let bounceMean = bounceSum / max(upper, 1.0);
    let skyMean = skySum / max(upper, 1.0);
    var total = 0.0;
    for (var i = 0u; i < 64u; i += 1u) {
        if texelDim[i] == 2u {
            var importance = 0.0;
            if bounceMean > 1.0e-5 {
                importance += dot(rayLight[i].rgb, vec3f(0.2126, 0.7152, 0.0722)) / bounceMean;
            }
            if skyMean > 1.0e-5 {
                importance += rayLight[i].a / skyMean;
            }
            if bounceMean <= 1.0e-5 && skyMean <= 1.0e-5 {
                importance = 1.0;
            }
            texelWeight[i] *= importance;
            total += texelWeight[i];
        }
    }
    let floorWeight = 0.1 * total / max(upper, 1.0);
    for (var i = 0u; i < 64u; i += 1u) {
        if texelDim[i] == 2u {
            texelWeight[i] += floorWeight;
        }
    }
    let dimBelow = 0.25 * (total / max(upper, 1.0) + floorWeight);
    var used = 0u;
    for (var block = 0u; block < 16u; block += 1u) {
        let first = (block / 4u) * 16u + (block % 4u) * 2u;
        let members = array<u32, 4>(first, first + 1u, first + 8u, first + 9u);
        var count = 0u;
        var dim = true;
        for (var m = 0u; m < 4u; m += 1u) {
            if texelDim[members[m]] == 2u {
                count += 1u;
                dim = dim && texelWeight[members[m]] < dimBelow;
            }
        }
        dim = dim && count >= 2u;
        for (var m = 0u; m < 4u; m += 1u) {
            if texelDim[members[m]] == 2u {
                texelDim[members[m]] = select(0u, 1u, dim);
            }
        }
        used += select(count, 1u, dim);
    }
    spareRays = 64u - min(used, 64u);
}

// research.md R5, second step: one ray for each dim block, one for every other texel above the plane, and the spare
// rays to the brightest of those as 2x2 sub-rays, three more each; what is left after them goes to the next one.
@if(!ADA_PROBE_EVALUATE)
fn shareGuidedRays() {
    let refined = spareRays / 3u;
    let remainder = spareRays % 3u;
    var blockRay = array<u32, 16>(64u, 64u, 64u, 64u, 64u, 64u, 64u, 64u, 64u, 64u, 64u, 64u, 64u, 64u, 64u, 64u);
    var next = 0u;
    for (var i = 0u; i < 64u; i += 1u) {
        texelFirst[i] = next;
        texelRays[i] = 0u;
        if texelDim[i] == 1u {
            let block = (i / 16u) * 4u + (i % 8u) / 2u;
            if blockRay[block] == 64u && next < 64u {
                blockRay[block] = next;
                rayTexel[next] = i;
                rayOrdinal[next] = PROBE_BLOCK_RAY;
                next += 1u;
            }
            texelFirst[i] = blockRay[block];
            texelRays[i] = select(0u, 1u, blockRay[block] < 64u);
        } else if texelWeight[i] > 0.0 {
            var count = 1u;
            if texelRank[i] < refined {
                count = 4u;
            } else if texelRank[i] == refined {
                count = 1u + remainder;
            }
            count = min(count, 64u - next);
            texelRays[i] = count;
            for (var k = 0u; k < count; k += 1u) {
                rayTexel[next + k] = i;
                rayOrdinal[next + k] = k;
            }
            next += count;
        }
    }
    for (var k = next; k < 64u; k += 1u) {
        rayTexel[k] = 64u;
        rayOrdinal[k] = 0u;
    }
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
    // texelDim holds 2 for the texels above the plane until weighRays decides which blocks are dim.
    texelDim[lane] = select(0u, 2u, upper);
    var previous = ProbeHistory(vec4f(0.0), 0.0);
    if active && grid.history.x == 1u && grid.history.z == 1u {
        previous = probePreviousLight(record.position.xyz, normal, probeTolerance(record.position.w), vec2i(local.xy), grid.tiles.xy);
    }
    let followsHistory = previous.weight > 1.0e-4;
    rayLight[lane] = select(vec4f(0.0), previous.light / max(previous.weight, 1.0e-4), followsHistory);
    if lane == 0u {
        // Every texel of a probe finds the same previous probes, so the first decides for all.
        probeGuided = select(0u, 1u, followsHistory);
    }
    workgroupBarrier();
    if lane == 0u {
        if probeGuided == 1u {
            weighRays();
        } else {
            shareRays();
        }
    }
    workgroupBarrier();
    // The place of each texel that traces its own rays among the others by weight; ties go to the lower index.
    var rank = 64u;
    if probeGuided == 1u && texelDim[lane] == 0u && texelWeight[lane] > 0.0 {
        rank = 0u;
        for (var j = 0u; j < 64u; j += 1u) {
            let heavier = texelWeight[j] > texelWeight[lane] || (texelWeight[j] == texelWeight[lane] && j < lane);
            if j != lane && texelDim[j] == 0u && texelWeight[j] > 0.0 && heavier {
                rank += 1u;
            }
        }
    }
    texelRank[lane] = rank;
    workgroupBarrier();
    if lane == 0u && probeGuided == 1u {
        shareGuidedRays();
    }
    workgroupBarrier();

    // One ray per invocation.
    var light = vec4f(0.0);
    var distance = 0.0;
    let texelIndex = rayTexel[lane];
    if active && texelIndex < 64u {
        let position = record.position.xyz;
        let level = max(levelAt(position), 0);
        let voxel = sky.levels[level].w;
        // Leave the surface as the Milestone 2 trace did, including the case of a surface right in front.
        var origin = position + normal * (2.0 * voxel);
        var blocked = false;
        if facesNearSurface(level, position, normal) {
            origin = position + normal * voxel;
            blocked = sceneDistance(level, origin) < 0.5 * voxel;
        } else {
            origin = leaveNeighbours(level, origin, normal);
        }
        if blocked {
            light = vec4f(cachedRadiance(level, origin), 0.0);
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
