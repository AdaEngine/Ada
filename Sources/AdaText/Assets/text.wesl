import ada_engine::view::projectPosition;

struct TextVertex {
    @builtin(position) position: vec4f,
    @location(0) foreground: vec4f,
    @location(1) outline: vec4f,
    @location(2) outlineWidth: f32,
    @location(3) uv: vec2f,
    @if(ADA_UI_ATLASES) @location(4) @interpolate(flat) atlas: i32,
}

@group(0) @binding(0) var fontAtlas: texture_2d<f32>;
@group(0) @binding(1) var fontSampler: sampler;
// Binding 2 belongs to the view uniform.
@if(ADA_UI_ATLASES) @group(0) @binding(3) var atlas1: texture_2d<f32>;
@if(ADA_UI_ATLASES) @group(0) @binding(4) var sampler1: sampler;
@if(ADA_UI_ATLASES) @group(0) @binding(5) var atlas2: texture_2d<f32>;
@if(ADA_UI_ATLASES) @group(0) @binding(6) var sampler2: sampler;
@if(ADA_UI_ATLASES) @group(0) @binding(7) var atlas3: texture_2d<f32>;
@if(ADA_UI_ATLASES) @group(0) @binding(8) var sampler3: sampler;

@vertex
fn text_vertex(
    @location(0) position: vec4f,
    @location(1) foreground: vec4f,
    @location(2) outline: vec4f,
    @location(3) outlineWidth: f32,
    @location(4) uv: vec2f,
    @if(ADA_UI_ATLASES) @location(5) atlas: i32,
) -> TextVertex {
    @if(!ADA_UI_ATLASES) return TextVertex(projectPosition(position), foreground, outline, outlineWidth, uv);
    @if(ADA_UI_ATLASES) return TextVertex(projectPosition(position), foreground, outline, outlineWidth, uv, atlas);
}

struct GlyphSample {
    msd: vec3f,
    size: vec2u,
}

@if(ADA_UI_ATLASES)
fn sampleAtlas(input: TextVertex) -> GlyphSample {
    // Implicit derivatives are unavailable after the per-primitive branch.
    let uv = input.uv;
    let dx = dpdx(uv);
    let dy = dpdy(uv);
    if input.atlas == 1 {
        return GlyphSample(textureSampleGrad(atlas1, sampler1, uv, dx, dy).rgb, textureDimensions(atlas1, 0));
    }
    if input.atlas == 2 {
        return GlyphSample(textureSampleGrad(atlas2, sampler2, uv, dx, dy).rgb, textureDimensions(atlas2, 0));
    }
    if input.atlas == 3 {
        return GlyphSample(textureSampleGrad(atlas3, sampler3, uv, dx, dy).rgb, textureDimensions(atlas3, 0));
    }
    return GlyphSample(textureSampleGrad(fontAtlas, fontSampler, uv, dx, dy).rgb, textureDimensions(fontAtlas, 0));
}

fn screenPixelRange(uv: vec2f, size: vec2u) -> f32 {
    // Keep this in sync with FontAtlasGenerator.atlasPixelRange.
    let unitRange = vec2f(4.0) / vec2f(size);
    let screenSize = vec2f(1.0) / fwidth(uv);
    return max(0.5 * dot(unitRange, screenSize), 1.0);
}

fn medianDistance(msd: vec3f) -> f32 {
    return max(min(msd.r, msd.g), min(max(msd.r, msd.g), msd.b));
}

@fragment
fn text_fragment(input: TextVertex) -> @location(0) vec4f {
    @if(!ADA_UI_ATLASES) let glyph = GlyphSample(
        textureSample(fontAtlas, fontSampler, input.uv).rgb, textureDimensions(fontAtlas, 0)
    );
    @if(ADA_UI_ATLASES) let glyph = sampleAtlas(input);
    let distance = screenPixelRange(input.uv, glyph.size) * (medianDistance(glyph.msd) - 0.5);
    let fillAlpha = clamp(distance + 0.5, 0.0, 1.0) * input.foreground.a;
    let outlineAlpha = clamp(distance + input.outlineWidth + 0.5, 0.0, 1.0) * input.outline.a;
    let visibleOutline = outlineAlpha * (1.0 - fillAlpha);
    let alpha = fillAlpha + visibleOutline;
    let premultiplied = input.foreground.rgb * fillAlpha + input.outline.rgb * visibleOutline;
    // The pipeline blends straight-alpha RGB.
    if alpha > 0.0 {
        return vec4f(premultiplied / alpha, alpha);
    }
    return vec4f(vec3f(0.0), alpha);
}
