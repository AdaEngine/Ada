// WESL port of Public/ShadowPCF.glsl. Filter comparison results, never depths.
// Read the nearest texel directly so 32-bit shadow atlases do not require filterable float textures.

fn adaNearestShadowDepth(shadowTexture: texture_2d<f32>, size: vec2i, uv: vec2f) -> f32 {
    let pixel = clamp(vec2i(uv * vec2f(size)), vec2i(0), size - vec2i(1));
    return textureLoad(shadowTexture, pixel, 0).r;
}

// Compute the clamped texel indices once per axis. The shadow atlas can
// contain neighboring cascades, so clamp in UV space before converting.
fn adaShadowAxis(base: f32, stepUV: f32, lo: f32, hi: f32, size: i32) -> vec4i {
    let offsets = vec4f(-1.0, 0.0, 1.0, 2.0);
    let uv = clamp((vec4f(base) + offsets + vec4f(0.5)) * stepUV, vec4f(lo), vec4f(hi));
    return clamp(vec4i(uv * f32(size)), vec4i(0), vec4i(size - 1));
}

fn adaWeightedShadowRow(depths: vec4f, receiver: f32, wx: vec4f, wy: f32, previous: f32) -> f32 {
    let values = wx * wy * select(vec4f(0.0), vec4f(1.0), vec4f(receiver) <= depths);
    return previous + values.x + values.y + values.z + values.w;
}

fn adaShadowRow(
    atlas: texture_2d<f32>, x: vec4i, y: i32, receiver: f32, wx: vec4f, wy: f32, previous: f32
) -> f32 {
    let depths = vec4f(
        textureLoad(atlas, vec2i(x.x, y), 0).r, textureLoad(atlas, vec2i(x.y, y), 0).r,
        textureLoad(atlas, vec2i(x.z, y), 0).r, textureLoad(atlas, vec2i(x.w, y), 0).r
    );
    return adaWeightedShadowRow(depths, receiver, wx, wy, previous);
}

// 3x3 PCF reconstructed continuously across texels with 4x4 weighted comparisons.
fn adaDirectionalShadowPCF(
    shadowTexture: texture_2d<f32>,
    uv: vec2f, texelSize: vec2f, minimum: vec2f, maximum: vec2f, receiverDepth: f32
) -> f32 {
    let texelPosition = uv / texelSize - vec2f(0.5);
    let base = floor(texelPosition);
    let fraction = fract(texelPosition);
    let size = vec2i(textureDimensions(shadowTexture));
    let x = adaShadowAxis(base.x, texelSize.x, minimum.x, maximum.x, size.x);
    let y = adaShadowAxis(base.y, texelSize.y, minimum.y, maximum.y, size.y);
    let wx = vec4f(1.0 - fraction.x, 1.0, 1.0, fraction.x);
    var visibility = adaShadowRow(shadowTexture, x, y.x, receiverDepth, wx, 1.0 - fraction.y, 0.0);
    visibility = adaShadowRow(shadowTexture, x, y.y, receiverDepth, wx, 1.0, visibility);
    visibility = adaShadowRow(shadowTexture, x, y.z, receiverDepth, wx, 1.0, visibility);
    visibility = adaShadowRow(shadowTexture, x, y.w, receiverDepth, wx, fraction.y, visibility);
    return visibility / 9.0;
}

// Metal gathers the four 2x2 blocks of the same 4x4 PCF footprint.
// The sampler's addressing modes cannot affect interior blocks. At an
// atlas or cascade boundary use the original per-texel clamping.
fn adaGatheredShadowPCF(
    atlas: texture_2d<f32>, state: sampler, uv: vec2f, stepUV: vec2f, minimum: vec2f, maximum: vec2f, receiver: f32
) -> f32 {
    let texelPosition = uv / stepUV - vec2f(0.5);
    let base = floor(texelPosition);
    let f = fract(texelPosition);
    let start = base * stepUV;
    let end = (base + vec2f(2.0)) * stepUV;
    if any(start - 0.5 * stepUV < minimum) || any(end + 0.5 * stepUV > maximum) {
        return adaDirectionalShadowPCF(atlas, uv, stepUV, minimum, maximum, receiver);
    }
    let a = textureGather(0, atlas, state, start);
    let b = textureGather(0, atlas, state, vec2f(end.x, start.y));
    let c = textureGather(0, atlas, state, vec2f(start.x, end.y));
    let d = textureGather(0, atlas, state, end);
    // WGSL gather lanes are bottom-left, bottom-right, top-right, top-left.
    let wx = vec4f(1.0 - f.x, 1.0, 1.0, f.x);
    var v = adaWeightedShadowRow(vec4f(a.wz, b.wz), receiver, wx, 1.0 - f.y, 0.0);
    v = adaWeightedShadowRow(vec4f(a.xy, b.xy), receiver, wx, 1.0, v);
    v = adaWeightedShadowRow(vec4f(c.wz, d.wz), receiver, wx, 1.0, v);
    v = adaWeightedShadowRow(vec4f(c.xy, d.xy), receiver, wx, f.y, v);
    return v / 9.0;
}

// Bounded PCSS: blocker search, then a footprint that grows with receiver/blocker separation.
fn adaDirectionalShadowPCSS(
    shadowTexture: texture_2d<f32>,
    uv: vec2f, texel: vec2f, minimum: vec2f, maximum: vec2f,
    receiverDepth: f32, shadowMatrix: mat4x4f, settings: vec4f, cascadeCount: f32
) -> f32 {
    let size = vec2i(textureDimensions(shadowTexture));
    var blockers = 0.0;
    var depthSum = 0.0;
    for (var i = 0; i < 16; i++) {
        let angle = f32(i) * 2.39996323;
        let disk = vec2f(cos(angle), sin(angle)) * sqrt((f32(i) + 0.5) / 16.0);
        let sampleUV = clamp(uv + disk * texel * settings.w, minimum, maximum);
        let depth = adaNearestShadowDepth(shadowTexture, size, sampleUV);
        if depth < receiverDepth {
            blockers += 1.0;
            depthSum += depth;
        }
    }
    // No early return: a data-dependent exit would make every later derivative operation in the caller non-uniform.
    var result = 1.0;
    if blockers >= 0.5 {
        let depthRow = vec3f(shadowMatrix[0].z, shadowMatrix[1].z, shadowMatrix[2].z);
        let separation = max(receiverDepth - depthSum / blockers, 0.0) / max(length(depthRow), 0.000001);
        let worldToUV = 0.5 * vec2f(
            length(vec3f(shadowMatrix[0].x, shadowMatrix[1].x, shadowMatrix[2].x)) / cascadeCount,
            length(vec3f(shadowMatrix[0].y, shadowMatrix[1].y, shadowMatrix[2].y))
        );
        let radius = clamp(separation * settings.y * worldToUV, texel, texel * settings.z);
        var visibility = 0.0;
        for (var i = 0; i < 24; i++) {
            let angle = f32(i) * 2.39996323;
            let disk = vec2f(cos(angle), sin(angle)) * sqrt((f32(i) + 0.5) / 24.0);
            let depth = adaNearestShadowDepth(shadowTexture, size, clamp(uv + disk * radius, minimum, maximum));
            visibility += select(0.0, 1.0, receiverDepth <= depth);
        }
        result = visibility / 24.0;
    }
    return result;
}
