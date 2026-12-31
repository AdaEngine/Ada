import package::cortao_common::{cortaoOctDecode, cortaoOctEncode};
import package::fullscreen::{FullscreenVertex, fullscreenVertex};

struct SSAOUniform {
    projection: mat4x4f,
    parameters: vec4f,
    passParameters: vec4f,
}

@group(0) @binding(0) var positionImage: texture_2d<f32>;
@group(0) @binding(1) var normalImage: texture_2d<f32>;
@group(0) @binding(2) var rawAO: texture_2d<f32>;
@group(0) @binding(3) var nearestSampler: sampler;
@group(0) @binding(4) var<uniform> ssao: SSAOUniform;

@vertex
fn ssao_vertex(@builtin(vertex_index) index: u32) -> FullscreenVertex {
    return fullscreenVertex(index);
}

fn sampleAt(image: texture_2d<f32>, uv: vec2f) -> vec3f {
    return textureSampleLevel(image, nearestSampler, uv, 0.0).xyz;
}

// The AO and bent-normal windows use the same guides. Return both
// channels of the octahedral encoding along with the guide weight.
fn guidedSample(uv: vec2f, pixel: vec2f, offset: vec2f, normal: vec3f, depth: f32, invTolerance: f32) -> vec4f {
    let at = clamp(uv + offset * pixel, pixel * 0.5, vec2f(1.0) - pixel * 0.5);
    let z = sampleAt(positionImage, at).z;
    let n = sampleAt(normalImage, at);
    let raw = textureSampleLevel(rawAO, nearestSampler, at, 0.0).rgb;
    let len2 = dot(n, n);
    let valid = z > 0.0 && len2 >= 0.01;
    let cosine = max(dot(normal, n) * inverseSqrt(max(len2, 0.01)), 0.0);
    let square = cosine * cosine;
    let fourth = square * square;
    let weight = exp(-abs(depth - z) * invTolerance) * fourth * fourth;
    return vec4f(raw, select(0.0, weight, valid));
}

// x = filtered visibility, yz = filtered bent normal (octahedral, 0...1) when passParameters.y is set.
fn bilateralAO(uv: vec2f, position: vec3f, normal: vec3f) -> vec3f {
    let pixel = 1.0 / vec2f(textureDimensions(rawAO, 0));
    var sum = 0.0;
    var bentSum = vec3f(0.0);
    var weightSum = 0.0;
    let hasBentNormal = ssao.passParameters.y > 0.5;
    let invTolerance = 1.0 / max(0.02, ssao.parameters.x * 0.1);
    if hasBentNormal {
        // The visibility window sits inside the wider 7 x 7 bent-normal
        // window. Decode before averaging and sample the overlap once.
        for (var y = -3; y <= 3; y++) {
            for (var x = -3; x <= 3; x++) {
                let offset = vec2f(f32(x), f32(y));
                let tap = guidedSample(uv, pixel, offset, normal, position.z, invTolerance);
                let d2 = dot(offset, offset);
                if abs(x) <= 2 && abs(y) <= 2 {
                    let weight = exp(-d2 / 4.0) * tap.w;
                    sum += tap.r * weight;
                    weightSum += weight;
                }
                bentSum += cortaoOctDecode(tap.gb * 2.0 - vec2f(1.0)) * (exp(-d2 / 8.0) * tap.w);
            }
        }
    } else {
        for (var y = -2; y <= 2; y++) {
            for (var x = -2; x <= 2; x++) {
                let offset = vec2f(f32(x), f32(y));
                let tap = guidedSample(uv, pixel, offset, normal, position.z, invTolerance);
                let weight = exp(-dot(offset, offset) / 4.0) * tap.w;
                sum += tap.r * weight;
                weightSum += weight;
            }
        }
    }
    if weightSum > 0.0001 {
        var bent = vec2f(0.5);
        if hasBentNormal && dot(bentSum, bentSum) > 0.0001 {
            bent = cortaoOctEncode(normalize(bentSum)) * 0.5 + vec2f(0.5);
        }
        return vec3f(sum / weightSum, bent);
    }
    return vec3f(1.0, 0.5, 0.5);
}

fn rawOcclusion(screenPosition: vec2f, position: vec3f, normal: vec3f) -> f32 {
    let helper = select(vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), abs(normal.y) < 0.95);
    let tangent = normalize(cross(helper, normal));
    let bitangent = cross(normal, tangent);
    let cell = floor(screenPosition) % 4.0;
    let rotation = fract(sin(dot(cell, vec2f(12.9898, 78.233))) * 43758.5453) * 6.2831853;
    var occlusion = 0.0;
    for (var index = 0; index < 32; index++) {
        if index >= i32(ssao.parameters.w) {
            break;
        }
        let fraction = (f32(index) + 0.5) / ssao.parameters.w;
        let radial = sqrt(fraction);
        let angle = f32(index) * 2.3999632 + rotation;
        let direction = tangent * cos(angle) * radial + bitangent * sin(angle) * radial + normal * sqrt(1.0 - fraction);
        let samplePoint = position + direction * ssao.parameters.x * mix(0.2, 1.0, fraction * fraction);
        let clip = ssao.projection * vec4f(samplePoint, 1.0);
        if clip.w <= 0.0 {
            continue;
        }
        let uv = clip.xy / clip.w * vec2f(0.5, -0.5) + 0.5;
        if any(uv < vec2f(0.0)) || any(uv > vec2f(1.0)) {
            continue;
        }
        let surface = sampleAt(positionImage, uv);
        // The spherical cutoff already bounds the depth difference by the
        // radius, so the former depth smoothstep was one for every accepted tap.
        let delta = surface - position;
        let inside = dot(delta, delta) <= ssao.parameters.x * ssao.parameters.x;
        occlusion += select(0.0, 1.0, inside && surface.z > 0.0 && surface.z < samplePoint.z - ssao.parameters.z);
    }
    return clamp(1.0 - occlusion / ssao.parameters.w * ssao.parameters.y, 0.1, 1.0);
}

@fragment
fn ssao_fragment(input: FullscreenVertex) -> @location(0) vec4f {
    let position = sampleAt(positionImage, input.uv);
    let normal = sampleAt(normalImage, input.uv);
    if length(normal) < 0.1 || position.z <= 0.0 {
        return vec4f(1.0);
    }
    let direction = normalize(normal);
    if ssao.passParameters.x > 0.5 {
        let filtered = bilateralAO(input.uv, position, direction);
        if ssao.passParameters.y > 0.5 {
            return vec4f(filtered, 1.0);
        }
        return vec4f(vec3f(filtered.x), 1.0);
    }
    return vec4f(vec3f(rawOcclusion(input.position.xy, position, direction)), 1.0);
}
