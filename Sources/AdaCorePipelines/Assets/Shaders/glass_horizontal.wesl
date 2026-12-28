import package::fullscreen::{FullscreenVertex, fullscreenVertex};
import package::glass_kernel::makeBlurKernel;

@group(0) @binding(0) var background: texture_2d<f32>;
@group(0) @binding(1) var backgroundSampler: sampler;

@vertex
fn glass_horizontal_vertex(@builtin(vertex_index) index: u32) -> FullscreenVertex {
    return fullscreenVertex(index);
}

@fragment
fn glass_horizontal_fragment(input: FullscreenVertex) -> @location(0) vec4f {
    let size = vec2f(textureDimensions(background, 0));
    let kernel = makeBlurKernel(14.0);
    // The destination centers 0.5, 1.5, 2.5, ... represent source positions 0.5, 1.0, 1.5, ...
    let center = vec2f(input.position.x * 0.5 + 0.25, input.position.y) / size;
    var value = textureSampleLevel(background, backgroundSampler, center, 0.0).rgb * kernel.centerWeight;
    for (var index = 0; index < 4; index++) {
        let offset = vec2f((f32(index + 1) * kernel.stepPx) / size.x, 0.0);
        let pair = textureSampleLevel(background, backgroundSampler, center - offset, 0.0).rgb
            + textureSampleLevel(background, backgroundSampler, center + offset, 0.0).rgb;
        value += pair * kernel.sideWeights[index];
    }
    return vec4f(value, 1.0);
}
