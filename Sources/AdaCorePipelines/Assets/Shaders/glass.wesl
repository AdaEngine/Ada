import ada_engine::view::projectPosition;
import package::glass_kernel::{BlurKernel, makeBlurKernel};

// WESL port of glass.glsl. Attribute and varying locations are unchanged.

struct GlassVertex {
    @builtin(position) position: vec4f,
    @location(0) color: vec4f,
    @location(1) texCoordinate: vec2f,
    @location(2) params0: vec4f,
    @location(3) params1: vec4f,
    @location(4) params2: vec4f,
    @location(5) params3: vec4f,
    @location(6) info0: vec4f,
    @location(7) info1: vec4f,
}

@group(0) @binding(0) var u_BackgroundTexture: texture_2d<f32>;
@group(0) @binding(1) var u_BackgroundSampler: sampler;
@if(ADA_GLASS_PREFILTERED) @group(0) @binding(3) var u_HorizontalGlassTexture: texture_2d<f32>;

@vertex
fn glass_vertex(
    @location(0) position: vec4f,
    @location(1) color: vec4f,
    @location(2) texCoordinate: vec2f,
    @location(3) params0: vec4f,   // x=blurRadius, y=cornerRadius, z=tintStrength, w=edgeShadow
    @location(4) params1: vec4f,   // x=cornerRoundnessExponent, y=glassThickness, z=refractiveIndex, w=dispersionStrength
    @location(5) params2: vec4f,   // x=fresnelDistanceRange, y=fresnelIntensity, z=fresnelEdgeSharpness, w=glareDistanceRange
    @location(6) params3: vec4f,   // x=glareAngleConvergence, y=glareOppositeSideBias, z=glareIntensity, w=glareEdgeSharpness
    @location(7) info0: vec4f,     // x=halfWidth, y=halfHeight, z=scaleFactor, w=opacity
    @location(8) info1: vec4f      // x=glareDirectionOffset, yzw reserved
) -> GlassVertex {
    return GlassVertex(projectPosition(position), color, texCoordinate, params0, params1, params2, params3, info0, info1);
}

fn sdRoundedBox(p: vec2f, b: vec2f, r: f32) -> f32 {
    let q = abs(p) - b + vec2f(r);
    return min(max(q.x, q.y), 0.0) + length(max(q, vec2f(0.0))) - r;
}

// GLSL smoothstep tolerates reversed edges (it evaluates the same polynomial); WGSL leaves them unspecified.
fn smoothstepAnyEdges(edge0: f32, edge1: f32, x: f32) -> f32 {
    let t = clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

fn sampleBg(uv: vec2f) -> vec4f {
    // Captures have one mip. Explicit LOD also keeps optical branches valid
    // under WebGPU derivative-uniformity validation.
    return textureSampleLevel(u_BackgroundTexture, u_BackgroundSampler, uv, 0.0);
}

@if(!ADA_GLASS_PREFILTERED)
fn sampleBlurRow(x: f32, left: vec4f, right: vec4f, y: f32, kernel: BlurKernel) -> vec3f {
    let nearest = sampleBg(vec2f(left.x, y)).rgb + sampleBg(vec2f(right.x, y)).rgb;
    let near = sampleBg(vec2f(left.y, y)).rgb + sampleBg(vec2f(right.y, y)).rgb;
    let far = sampleBg(vec2f(left.z, y)).rgb + sampleBg(vec2f(right.z, y)).rgb;
    let farthest = sampleBg(vec2f(left.w, y)).rgb + sampleBg(vec2f(right.w, y)).rgb;
    return sampleBg(vec2f(x, y)).rgb * kernel.centerWeight
        + nearest * kernel.sideWeights.x + near * kernel.sideWeights.y
        + far * kernel.sideWeights.z + farthest * kernel.sideWeights.w;
}

@if(!ADA_GLASS_PREFILTERED)
fn sampleBlurredAll(uv: vec2f, texelSize: vec2f, kernel: BlurKernel) -> vec3f {
    // The 2D Gaussian is the product of two 1D weights. Keep the original
    // 81 sample positions and compute clamped horizontal coordinates once.
    let offsetsPx = vec4f(1.0, 2.0, 3.0, 4.0) * kernel.stepPx;
    let left = clamp(vec4f(uv.x) - offsetsPx * texelSize.x, vec4f(0.001), vec4f(0.999));
    let right = clamp(vec4f(uv.x) + offsetsPx * texelSize.x, vec4f(0.001), vec4f(0.999));
    var value = sampleBlurRow(uv.x, left, right, uv.y, kernel) * kernel.centerWeight;
    for (var index = 0; index < 4; index++) {
        let offset = (f32(index + 1) * kernel.stepPx) * texelSize.y;
        let above = clamp(uv.y - offset, 0.001, 0.999);
        let below = clamp(uv.y + offset, 0.001, 0.999);
        let pair = sampleBlurRow(uv.x, left, right, above, kernel) + sampleBlurRow(uv.x, left, right, below, kernel);
        value += pair * kernel.sideWeights[index];
    }
    return value;
}

@if(ADA_GLASS_PREFILTERED)
fn sampleBlurredAll(uv: vec2f, texelSize: vec2f, kernel: BlurKernel) -> vec3f {
    let backgroundSize = vec2f(textureDimensions(u_BackgroundTexture, 0));
    let filteredSize = vec2f(textureDimensions(u_HorizontalGlassTexture, 0));
    let scale = backgroundSize * vec2f(2.0, 1.0) / filteredSize;
    // Original x = 0.5 maps to the first half-grid texel center.
    let x = uv.x * scale.x - 0.5 / filteredSize.x;
    var value = textureSampleLevel(u_HorizontalGlassTexture, u_BackgroundSampler, vec2f(x, uv.y * scale.y), 0.0).rgb * kernel.centerWeight;
    for (var index = 0; index < 4; index++) {
        let offset = (f32(index + 1) * kernel.stepPx) * texelSize.y;
        let above = clamp(uv.y - offset, 0.001, 0.999) * scale.y;
        let below = clamp(uv.y + offset, 0.001, 0.999) * scale.y;
        let pair = textureSampleLevel(u_HorizontalGlassTexture, u_BackgroundSampler, vec2f(x, above), 0.0).rgb
            + textureSampleLevel(u_HorizontalGlassTexture, u_BackgroundSampler, vec2f(x, below), 0.0).rgb;
        value += pair * kernel.sideWeights[index];
    }
    return value;
}

@fragment
fn glass_fragment(input: GlassVertex) -> @location(0) vec4f {
    let blurRadius = input.params0.x;
    let cornerRadius = input.params0.y;
    let glassTintStr = saturate(input.params0.z);
    let edgeShadowStr = saturate(input.params0.w);

    let glassThickness = max(0.0, input.params1.y);
    let refractiveIndex = max(1.0, input.params1.z);
    let dispersionStrength = saturate(input.params1.w);

    let halfW = input.info0.x;
    let halfH = input.info0.y;
    let scaleFactor = max(input.info0.z, 1.0);
    let glassOpacity = saturate(input.info0.w);

    let bgTexSize = vec2f(textureDimensions(u_BackgroundTexture, 0));
    let texelSize = vec2f(1.0) / bgTexSize;

    // Local position from center (logical pixels).
    let localPos = (input.texCoordinate - vec2f(0.5)) * 2.0 * vec2f(halfW, halfH);
    let halfSize = vec2f(halfW, halfH);

    // --- SDF (simple rounded box, like OpenGlass) ---
    let sdf = sdRoundedBox(localPos, halfSize, cornerRadius);
    let edgeAA = max(length(vec2f(dpdx(sdf), dpdy(sdf))), 0.5);
    if sdf > edgeAA {
        discard;
    }

    let distFromEdge = -sdf;
    let effectiveSize = min(halfW * 2.0, halfH * 2.0);

    // --- Edge-band refraction (OpenGlass approach) ---
    let edgeBandMul = 0.1;
    let edgeBand = effectiveSize * edgeBandMul;
    var edgeFactor = 1.0 - smoothstep(0.0, edgeBand, distFromEdge);
    edgeFactor = edgeFactor * edgeFactor * edgeFactor * 2.0;

    let aa = saturate(0.5 - sdf / (edgeAA * 2.0));
    let borderWidth = 1.5;
    let borderInner = smoothstepAnyEdges(borderWidth, 0.2, distFromEdge);
    let borderOuter = saturate(distFromEdge / (edgeAA * 0.8));
    let borderMask = borderInner * borderOuter * aa;

    // Zoom / magnification from glass thickness.
    let zoom = 1.0 + glassThickness * 0.0015;
    let normFromCenter = localPos / max(halfSize, vec2f(1e-4));
    let distNorm = length(normFromCenter);
    let zoomFactor = max(0.0, 1.0 - distNorm * distNorm);
    let zoomStrength = zoom - 1.0;
    let minSide = min(halfW, halfH);
    let magOffset = -normFromCenter * zoomFactor * zoomStrength * minSide;

    // Refraction and chromatic aberration strengths.
    let refrStr = (refractiveIndex - 1.0) * 5.0;
    let disp = edgeFactor * refrStr * edgeBand;
    let chrome = edgeFactor * dispersionStrength * 4.0;

    // Only the refracted edge and directional border use the SDF gradient.
    var borderNorm = vec2f(0.0);
    if disp != 0.0 || chrome != 0.0 || borderMask != 0.0 {
        let sdfXp = sdRoundedBox(localPos + vec2f(1.0, 0.0), halfSize, cornerRadius);
        let sdfXm = sdRoundedBox(localPos - vec2f(1.0, 0.0), halfSize, cornerRadius);
        let sdfYp = sdRoundedBox(localPos + vec2f(0.0, 1.0), halfSize, cornerRadius);
        let sdfYm = sdRoundedBox(localPos - vec2f(0.0, 1.0), halfSize, cornerRadius);
        let sdfGrad = vec2f(sdfXp - sdfXm, sdfYp - sdfYm);
        let gradLen = length(sdfGrad);
        borderNorm = select(vec2f(0.0), sdfGrad / gradLen, gradLen > 1e-4);
    }
    let toCenter = -borderNorm;
    let greenOff = toCenter * disp + magOffset;

    let blurPhysical = max(blurRadius * scaleFactor, 0.0);
    let fragPx = input.position.xy;
    let greenUV = clamp((fragPx + greenOff * scaleFactor) / bgTexSize, vec2f(0.001), vec2f(0.999));

    var color: vec3f;
    if chrome == 0.0 {
        if blurPhysical < 0.5 {
            color = sampleBg(greenUV).rgb;
        } else {
            color = sampleBlurredAll(greenUV, texelSize, makeBlurKernel(blurPhysical));
        }
    } else {
        let redOff = toCenter * (disp + chrome) + magOffset;
        let blueOff = toCenter * (disp - chrome) + magOffset;
        let redUV = clamp((fragPx + redOff * scaleFactor) / bgTexSize, vec2f(0.001), vec2f(0.999));
        let blueUV = clamp((fragPx + blueOff * scaleFactor) / bgTexSize, vec2f(0.001), vec2f(0.999));
        if blurPhysical < 0.5 {
            color = vec3f(sampleBg(redUV).r, sampleBg(greenUV).g, sampleBg(blueUV).b);
        } else {
            let kernel = makeBlurKernel(blurPhysical);
            color = vec3f(
                sampleBlurredAll(redUV, texelSize, kernel).r,
                sampleBlurredAll(greenUV, texelSize, kernel).g,
                sampleBlurredAll(blueUV, texelSize, kernel).b
            );
        }
    }

    // --- Luminance-adaptive tinting (OpenGlass light-mode path) ---
    let lum = dot(color, vec3f(0.299, 0.587, 0.114));
    let tintAmount = max(lum, 0.08) * glassTintStr * mix(1.0, 0.35, lum);
    color = vec3f(1.0) - (vec3f(1.0) - color) * (1.0 - tintAmount);

    // --- Shadow ---
    let shadowScale = saturate(1.0 - lum * 0.8);
    let overallShadow = 0.02 * shadowScale;
    let edgeShadow = (1.0 - smoothstep(0.0, 20.0, distFromEdge)) * edgeShadowStr * shadowScale;
    color = color * (1.0 - overallShadow - edgeShadow);

    // --- Thin directional border (OpenGlass style, softened) ---
    let lightDir = normalize(vec2f(1.0, 1.0));
    var dirFactor = abs(dot(borderNorm, lightDir));
    dirFactor = dirFactor * dirFactor;
    let borderLight = mix(0.35, 0.70, dirFactor) * mix(0.5, 1.0, lum);
    color = mix(color, vec3f(1.0), borderMask * borderLight * 0.6);

    // Optional tint color overlay from vertex data.
    color = mix(color, input.color.rgb, input.color.a * 0.3);

    return vec4f(clamp(color, vec3f(0.0), vec3f(1.0)), aa * glassOpacity);
}
