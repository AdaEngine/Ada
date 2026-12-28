struct BlurKernel {
    stepPx: f32,
    centerWeight: f32,
    sideWeights: vec4f,
}

fn makeBlurKernel(radius: f32) -> BlurKernel {
    // At and above four pixels, the ratio stepPx / sigma is constant.
    let standardRatio = 1.0 / (4.0 * 0.42);
    var firstWeight = exp(-0.5 * standardRatio * standardRatio);
    if radius < 4.0 {
        let sigma = max(radius * 0.42, 1.0);
        firstWeight = exp(-0.5 / (sigma * sigma));
    }
    // At distances 1 through 4, the Gaussian weights are q^(1, 4, 9, 16).
    let squared = firstWeight * firstWeight;
    let fourth = squared * squared;
    let eighth = fourth * fourth;
    let weights = vec4f(firstWeight, fourth, eighth * firstWeight, eighth * eighth);
    let center = 1.0 / (1.0 + 2.0 * dot(weights, vec4f(1.0)));
    return BlurKernel(max(radius * 0.25, 1.0), center, weights * center);
}
