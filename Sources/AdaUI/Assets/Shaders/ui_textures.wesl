import ada_engine::view::projectPosition;

struct QuadVertex {
    @builtin(position) position: vec4f,
    @location(0) color: vec4f,
    @location(1) uv: vec2f,
    @location(2) @interpolate(flat) image: i32,
}

@group(0) @binding(0) var image0: texture_2d<f32>;
@group(0) @binding(1) var sampler0: sampler;
// Binding 2 belongs to the view uniform.
@group(0) @binding(3) var image1: texture_2d<f32>;
@group(0) @binding(4) var sampler1: sampler;
@group(0) @binding(5) var image2: texture_2d<f32>;
@group(0) @binding(6) var sampler2: sampler;
@group(0) @binding(7) var image3: texture_2d<f32>;
@group(0) @binding(8) var sampler3: sampler;

@vertex
fn quad_vertex(
    @location(0) position: vec4f,
    @location(1) color: vec4f,
    @location(2) uv: vec2f,
    @location(3) image: i32,
) -> QuadVertex {
    // Slot zero stays bound to the fill texture. A new ordered draw is
    // started whenever another image needs an occupied slot.
    let slot = select(1 + (image - 1) % 3, 0, image == 0);
    return QuadVertex(projectPosition(position), color, uv, slot);
}

fn sampleImage(input: QuadVertex) -> vec4f {
    let uv = input.uv;
    let dx = dpdx(uv);
    let dy = dpdy(uv);
    if input.image == 1 {
        return textureSampleGrad(image1, sampler1, uv, dx, dy);
    }
    if input.image == 2 {
        return textureSampleGrad(image2, sampler2, uv, dx, dy);
    }
    if input.image == 3 {
        return textureSampleGrad(image3, sampler3, uv, dx, dy);
    }
    return textureSampleGrad(image0, sampler0, uv, dx, dy);
}

@fragment
fn quad_fragment(input: QuadVertex) -> @location(0) vec4f {
    let color = sampleImage(input) * input.color;
    if color.a == 0.0 {
        discard;
    }
    return color;
}
