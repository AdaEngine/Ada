import package::global_illumination_trace_3d::sky;
import package::screen_probe_common::{
    ProbeRecord, probeNormal, probeIsValid, probeSlot, probeAtlasOrigin, probeTileCoordinate
};

// The previous frame's screen probes as a history of this frame's (research.md R6): the temporal pass blends it in,
// and the trace guides its rays by it (research.md R5). The probe's position is reprojected with the previous camera;
// the four previous regular probes around it, and the extra probes of their tiles, that lie on its plane and face its
// way give the history of a texel, weighted bilinearly.

@group(0) @binding(52) var<storage, read> previousProbes: array<ProbeRecord>;
@group(0) @binding(53) var<storage, read> previousTiles: array<vec4u>;
@group(0) @binding(54) var previousHistory: texture_2d<f32>;

// The history of one texel and the sum of its weights; zero weight when no previous probe matches.
struct ProbeHistory {
    light: vec4f,
    weight: f32,
}

// The weight of a probe as history or neighbour of a probe at `position` with `normal`: zero off its plane or facing
// away, else the agreement of the normals to the fourth power.
fn probeAgreement(record: ProbeRecord, position: vec3f, normal: vec3f, tolerance: f32) -> f32 {
    if !probeIsValid(record) {
        return 0.0;
    }
    let facing = max(dot(probeNormal(record), normal), 0.0);
    if abs(dot(record.position.xyz - position, normal)) >= tolerance || facing <= 0.0 {
        return 0.0;
    }
    return facing * facing * facing * facing;
}

// The history of the texel `local` of a probe at `position`; `tiles` holds the tile columns and rows.
fn probePreviousLight(position: vec3f, normal: vec3f, tolerance: f32, local: vec2i, tiles: vec2u) -> ProbeHistory {
    var found = ProbeHistory(vec4f(0.0), 0.0);
    let reprojected = sky.previousViewProjection * vec4f(position, 1.0);
    if reprojected.w <= 0.0 {
        return found;
    }
    let screen = reprojected.xy / reprojected.w * vec2f(0.5, -0.5) + vec2f(0.5);
    if any(screen < vec2f(0.0)) || any(screen >= vec2f(1.0)) {
        return found;
    }
    let tileCoordinate = probeTileCoordinate(sky.viewport.xy + screen * sky.viewport.zw);
    let corner = vec2i(floor(tileCoordinate));
    let fraction = tileCoordinate - floor(tileCoordinate);
    let lastTile = vec2i(tiles) - vec2i(1);
    let regularCount = tiles.x * tiles.y;
    for (var i = 0; i < 4; i += 1) {
        let cornerStep = vec2i(i & 1, i >> 1);
        let previousTile = clamp(corner + cornerStep, vec2i(0), lastTile);
        let previousIndex = u32(previousTile.y) * tiles.x + u32(previousTile.x);
        let bilinear = abs(1.0 - f32(cornerStep.x) - fraction.x) * abs(1.0 - f32(cornerStep.y) - fraction.y);
        let previousExtras = previousTiles[previousIndex];
        for (var k = 0u; k <= min(previousExtras.x, 4u); k += 1u) {
            let candidate = select(previousIndex, regularCount + probeSlot(previousExtras, max(k, 1u) - 1u), k > 0u);
            let candidateWeight = bilinear * probeAgreement(previousProbes[candidate], position, normal, tolerance);
            if candidateWeight > 0.0 {
                found.light += textureLoad(previousHistory, probeAtlasOrigin(candidate) + local, 0) * candidateWeight;
                found.weight += candidateWeight;
            }
        }
    }
    return found;
}
