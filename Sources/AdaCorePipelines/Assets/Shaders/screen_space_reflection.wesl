import package::cortao_common::{cortaoOctDecode};
import package::fullscreen::{FullscreenVertex, fullscreenVertex};
import package::environment_composite::{
    sceneColor, normalRoughness, viewPositionMetallic, linearSampler, gBufferSampler, environment,
    srgbToLinear, presentColor, applyFog, atmosphereActive, atmosphereSky, applyAerialPerspective, cloudsActive, applyClouds,
};

@group(0) @binding(5) var environmentImage: texture_2d<f32>;
@group(0) @binding(6) var radianceImage: texture_2d<f32>;
@group(0) @binding(7) var radianceSampler: sampler;
@group(0) @binding(8) var indirectImage: texture_2d<f32>;
@group(0) @binding(9) var aoImage: texture_2d<f32>;
@group(0) @binding(10) var iblSampler: sampler;
@group(0) @binding(17) var reflectionResponse: texture_2d<f32>;
@group(0) @binding(18) var prefilteredEnvironment: texture_2d<f32>;
@group(0) @binding(20) var diffuseImage: texture_2d<f32>;
// Diffuse image-based light and the diffuse surface response, for bent-normal lighting (diffuseGI.w).
@if(ADA_CORTAO_BENT_NORMALS) @group(0) @binding(26) var irradianceImage: texture_2d<f32>;
@if(ADA_CORTAO_BENT_NORMALS) @group(0) @binding(27) var diffuseSurfaceImage: texture_2d<f32>;

const PI: f32 = 3.14159265359;
const MINIMUM_TRACED_REFLECTIVITY: f32 = 0.004;

@vertex
fn ssr_vertex(@builtin(vertex_index) index: u32) -> FullscreenVertex {
    return fullscreenVertex(index);
}

fn sampleAt(image: texture_2d<f32>, imageSampler: sampler, uv: vec2f) -> vec4f {
    return textureSampleLevel(image, imageSampler, uv, 0.0);
}

fn sampleDiffuseGI(uv: vec2f, position: vec3f, normal: vec3f) -> vec3f {
    if environment.diffuseGI.x < 0.5 {
        return vec3f(0.0);
    }
    let size = vec2f(textureDimensions(diffuseImage, 0));
    let pixel = uv * size - 0.5;
    let base = floor(pixel);
    let fraction = fract(pixel);
    var sum = vec3f(0.0);
    var weights = 0.0;
    for (var y = 0; y <= 1; y++) {
        for (var x = 0; x <= 1; x++) {
            let at = clamp((base + vec2f(f32(x), f32(y)) + 0.5) / size, vec2f(0.0), vec2f(1.0));
            let otherPosition = sampleAt(viewPositionMetallic, gBufferSampler, at).xyz;
            let otherNormal = sampleAt(normalRoughness, gBufferSampler, at).xyz;
            if length(otherNormal) < 0.1 {
                continue;
            }
            let bilinear = select(fraction.x, 1.0 - fraction.x, x == 0) * select(fraction.y, 1.0 - fraction.y, y == 0);
            let weight = bilinear * pow(max(dot(normal, normalize(otherNormal)), 0.0), 16.0)
                * exp(-abs(position.z - otherPosition.z) / max(0.04, environment.diffuseGI.y * 4.0));
            sum += sampleAt(diffuseImage, gBufferSampler, at).rgb * weight;
            weights += weight;
        }
    }
    return sum / max(weights, 0.00001);
}

fn skyUV(direction: vec3f) -> vec2f {
    return vec2f(atan2(direction.z, direction.x) / (2.0 * PI) + 0.5, asin(clamp(direction.y, -1.0, 1.0)) / PI + 0.5);
}

fn rotateSky(direction: vec3f, angle: f32) -> vec3f {
    let rotated = mat2x2f(cos(angle), -sin(angle), sin(angle), cos(angle)) * direction.xz;
    return vec3f(rotated.x, direction.y, rotated.y);
}

// Procedural stars as radiance, without the sky behind them.
fn starLayer(direction: vec3f) -> vec3f {
    let gridPosition = skyUV(direction) * vec2f(220.0, 110.0);
    var hashInput = fract(vec3f(floor(gridPosition), environment.starfield.w) * vec3f(0.1031, 0.1030, 0.0973));
    hashInput += dot(hashInput, hashInput.yzx + 33.33);
    let existence = fract((hashInput.x + hashInput.y) * hashInput.z);
    let offset = vec2f(fract(existence * 17.17 + hashInput.x), fract(existence * 31.73 + hashInput.y));
    let distanceToStar = length((fract(gridPosition) - offset) / max(environment.starfield.z, 0.1));
    let threshold = mix(0.998, 0.72, environment.starfield.x);
    let starExists = step(threshold, existence);
    let star = (1.0 - smoothstep(0.0, 0.11, distanceToStar)) * starExists;
    let glow = (1.0 - smoothstep(0.0, 0.42, distanceToStar)) * starExists * 0.22;
    let starColor = mix(vec3f(1.0, 0.72, 0.46), vec3f(0.58, 0.76, 1.0), fract(existence * 47.0));
    return starColor * (star + glow) * environment.starfield.y;
}

fn proceduralSky(direction: vec3f) -> vec3f {
    let height = clamp(direction.y, -1.0, 1.0);
    let hemisphere = select(environment.groundColor.rgb, environment.zenithColor.rgb, height >= 0.0);
    let sky = mix(environment.horizonColor.rgb, hemisphere, pow(abs(height), 0.55));
    @if(ADA_PROCEDURAL_COMPOSITE) return sky;
    @if(!ADA_PROCEDURAL_COMPOSITE) {
        if environment.environmentFlags.w < 0.5 {
            return sky;
        }
        return sky + starLayer(direction);
    }
}

// Preserve implicit LOD for authored sky textures, including calls from the reflective surface branch.
@diagnostic(off, derivative_uniformity)
fn sampleSky(viewDirection: vec3f, showsSun: bool) -> vec3f {
    @if(!ADA_PROCEDURAL_COMPOSITE) {
        // An enabled atmosphere owns the sky, whatever the skybox settings say.
        if atmosphereActive() {
            let atmosphereDirection = normalize((environment.inverseView * vec4f(viewDirection, 0.0)).xyz);
            let stars = select(vec3f(0.0), starLayer(atmosphereDirection), environment.environmentFlags.w > 0.5);
            return atmosphereSky(atmosphereDirection, stars, showsSun);
        }
        if environment.environmentFlags.x < 0.5 {
            return srgbToLinear(environment.clearColor.rgb);
        }
    }
    let direction = normalize((environment.inverseView * vec4f(viewDirection, 0.0)).xyz);
    @if(!ADA_PROCEDURAL_COMPOSITE) {
        if environment.ibl.x > 0.5 && environment.ibl.w > 0.5 {
            return textureSample(radianceImage, radianceSampler, skyUV(rotateSky(direction, environment.ibl.z))).rgb * environment.ibl.y;
        }
        if environment.environmentFlags.y > 0.5 {
            return srgbToLinear(textureSample(environmentImage, linearSampler, skyUV(direction)).rgb) * environment.environmentFlags.z;
        }
    }
    return srgbToLinear(proceduralSky(direction)) * environment.environmentFlags.z;
}

// Sky seen in a reflection. The sky-view table has no mip levels, so a rough surface averages sixteen taps on a spiral
// whose cone widens with roughness. The spiral is rotated per pixel so the blur reads as fine grain, which the display
// dither hides, rather than as contour rings. Without an atmosphere this is the plain sky sample.
fn sampleSkyReflection(viewDirection: vec3f, roughness: f32, pixel: vec2f) -> vec3f {
    @if(ADA_PROCEDURAL_COMPOSITE) return sampleSky(viewDirection, false);
    @if(!ADA_PROCEDURAL_COMPOSITE) {
        if !atmosphereActive() {
            return sampleSky(viewDirection, false);
        }
        let center = normalize((environment.inverseView * vec4f(viewDirection, 0.0)).xyz);
        let spread = roughness * roughness * 2.0;
        if spread < 0.02 {
            return atmosphereSky(center, vec3f(0.0), false);
        }
        let helper = select(vec3f(0.0, 1.0, 0.0), vec3f(1.0, 0.0, 0.0), abs(center.y) > 0.99);
        let tangent = normalize(cross(helper, center));
        let bitangent = cross(center, tangent);
        let rotation = fract(52.9829189 * fract(dot(pixel, vec2f(0.06711056, 0.00583715)))) * 6.2831853;
        var sum = vec3f(0.0);
        for (var index = 0; index < 16; index++) {
            let radius = sqrt((f32(index) + 0.5) / 16.0) * spread;
            let angle = f32(index) * 2.3999632 + rotation;
            let offset = tangent * (cos(angle) * radius) + bitangent * (sin(angle) * radius);
            sum += atmosphereSky(normalize(center + offset), vec3f(0.0), false);
        }
        return sum / 16.0;
    }
}

fn edgeVisibility(uv: vec2f) -> f32 {
    let edge = min(uv, vec2f(1.0) - uv);
    return smoothstep(0.0, environment.reflectionQuality.z, min(edge.x, edge.y));
}

fn blurredScene(uv: vec2f, roughness: f32) -> vec3f {
    let radius = 0.012 * roughness * roughness;
    let horizontal = vec2f(radius, 0.0);
    let vertical = vec2f(0.0, radius);
    return sampleAt(sceneColor, linearSampler, uv).rgb * 0.4
        + sampleAt(sceneColor, linearSampler, uv + horizontal).rgb * 0.15
        + sampleAt(sceneColor, linearSampler, uv - horizontal).rgb * 0.15
        + sampleAt(sceneColor, linearSampler, uv + vertical).rgb * 0.15
        + sampleAt(sceneColor, linearSampler, uv - vertical).rgb * 0.15;
}

struct ScreenPoint {
    uv: vec2f,
    visible: bool,
}

fn projectToScreen(point: vec3f) -> ScreenPoint {
    let clip = environment.projection * vec4f(point, 1.0);
    if clip.w <= 0.0 {
        return ScreenPoint(vec2f(0.0), false);
    }
    let uv = clip.xy / clip.w * vec2f(0.5, -0.5) + 0.5;
    return ScreenPoint(uv, !(any(uv <= vec2f(0.0)) || any(uv >= vec2f(1.0))));
}

fn depthBehindSurface(point: vec3f, uv: vec2f) -> f32 {
    let scenePosition = sampleAt(viewPositionMetallic, gBufferSampler, uv).xyz;
    return select(-1000000.0, point.z - scenePosition.z, dot(scenePosition, scenePosition) > 0.00000001);
}

// Use double strides for the march and four refinements after crossing a surface.
fn traceReflection(origin: vec3f, direction: vec3f) -> ScreenPoint {
    let stride = environment.reflection.z * 2.0;
    let thickness = environment.reflection.w;
    let step = direction * stride;
    let limitSquared = environment.reflection.y * environment.reflection.y;
    var previous = origin + direction * thickness;
    var ray = previous;
    let steps = (min(i32(environment.reflectionQuality.x), 64) + 1) / 2;
    for (var stepIndex = 0; stepIndex < steps; stepIndex++) {
        ray += step;
        let offset = ray - origin;
        if dot(offset, offset) > limitSquared {
            break;
        }
        let projected = projectToScreen(ray);
        if !projected.visible {
            break;
        }
        let behind = depthBehindSurface(ray, projected.uv);
        if behind > 0.0 && behind < stride + thickness {
            var nearPoint = previous;
            var farPoint = ray;
            // Each accepted far endpoint is visible and has a positive
            // depth delta. Keep that sample through the last refinement.
            var hit = projected;
            var hitDepth = behind;
            for (var refinement = 0; refinement < 4; refinement++) {
                let middle = (nearPoint + farPoint) * 0.5;
                let projectedMiddle = projectToScreen(middle);
                if !projectedMiddle.visible {
                    break;
                }
                let middleDepth = depthBehindSurface(middle, projectedMiddle.uv);
                if middleDepth > 0.0 {
                    farPoint = middle;
                    hit = projectedMiddle;
                    hitDepth = middleDepth;
                } else {
                    nearPoint = middle;
                }
            }
            if hitDepth <= thickness {
                return hit;
            }
        }
        previous = ray;
    }
    return ScreenPoint(vec2f(0.0), false);
}

// x = visibility, yzw = bent normal in view space (zero when the pass produced none).
fn ambientOcclusion(uv: vec2f, position: vec3f, normal: vec3f) -> vec4f {
    if environment.quality.x < 0.5 {
        return vec4f(1.0, 0.0, 0.0, 0.0);
    }
    let hasBentNormal = environment.diffuseGI.w > 0.5;
    let size = vec2f(textureDimensions(aoImage, 0));
    let base = floor(uv * size - 0.5);
    let fraction = fract(uv * size - 0.5);
    var sum = 0.0;
    var bentSum = vec3f(0.0);
    var weights = 0.0;
    for (var y = 0; y < 2; y++) {
        for (var x = 0; x < 2; x++) {
            let at = clamp((base + vec2f(f32(x), f32(y)) + 0.5) / size, 0.5 / size, vec2f(1.0) - 0.5 / size);
            let other = sampleAt(viewPositionMetallic, gBufferSampler, at).xyz;
            let otherNormal = sampleAt(normalRoughness, gBufferSampler, at).xyz;
            if other.z <= 0.0 || length(otherNormal) < 0.1 {
                continue;
            }
            let bilinear = select(fraction.x, 1.0 - fraction.x, x == 0) * select(fraction.y, 1.0 - fraction.y, y == 0);
            let cosine = max(dot(normal, normalize(otherNormal)), 0.0);
            let square = cosine * cosine;
            let fourth = square * square;
            let weight = bilinear * exp(-abs(position.z - other.z) / max(0.02, environment.quality.y * 0.1)) * fourth * fourth;
            let aoTexel = sampleAt(aoImage, gBufferSampler, at);
            sum += aoTexel.r * weight;
            if hasBentNormal {
                bentSum += cortaoOctDecode(aoTexel.gb * 2.0 - vec2f(1.0)) * weight;
            }
            weights += weight;
        }
    }
    if weights > 0.0001 {
        var bent = vec3f(0.0);
        if hasBentNormal && dot(bentSum, bentSum) > 0.0001 {
            bent = normalize(bentSum);
        }
        return vec4f(sum / weights, bent);
    }
    return vec4f(1.0, 0.0, 0.0, 0.0);
}

// Fraction of the reflection lobe that sees open sky, from the intersection of two cones (Jimenez et al. 2016,
// "Practical Real-Time Strategies for Accurate Indirect Occlusion"): the visibility cone around the bent normal, whose
// half-angle follows from the cosine-weighted visibility (V = sin^2 of the half-angle), and the reflection lobe around
// the mirror direction, whose half-angle grows with roughness. Both are caps on the sphere, so the overlap is
// interpolated between "no overlap" and "one cap inside the other". The result never drops below the scalar
// visibility, so the new term cannot darken more than the old one.
fn specularOcclusion(visibility: f32, bent: vec3f, reflectionDirection: vec3f, roughness: f32) -> f32 {
    let visibleAngle = asin(sqrt(clamp(visibility, 0.0, 1.0)));
    let lobeAngle = max(roughness, 0.1) * (0.5 * PI);
    let between = acos(clamp(dot(bent, reflectionDirection), -1.0, 1.0));
    let lobeArea = 1.0 - cos(lobeAngle);
    let visibleArea = 1.0 - cos(visibleAngle);
    let difference = abs(visibleAngle - lobeAngle);
    let sum = visibleAngle + lobeAngle;
    let contact = clamp((sum - between) / max(sum - difference, 0.0001), 0.0, 1.0);
    let overlap = min(lobeArea, visibleArea) * smoothstep(0.0, 1.0, contact);
    return clamp(overlap / max(lobeArea, 0.0001), visibility, 1.0);
}

@diagnostic(off, derivative_uniformity)
fn probeReflection(viewPosition: vec3f, viewDirection: vec3f, roughness: f32) -> vec3f {
    var direction = normalize((environment.inverseView * vec4f(viewDirection, 0.0)).xyz);
    let position = (environment.inverseView * vec4f(viewPosition, 1.0)).xyz;
    let minimum = environment.probeMinimum.xyz;
    let maximum = environment.probeMaximum.xyz;
    if environment.probePosition.w > 0.5 && all(position >= minimum) && all(position <= maximum) {
        let flatAxis = abs(direction) < vec3f(0.000001);
        let safeDirection = select(direction, vec3f(0.000001), flatAxis);
        let boundary = select(minimum, maximum, direction >= vec3f(0.0));
        let travel = select((boundary - position) / safeDirection, vec3f(1e20), flatAxis);
        let projected = position + direction * min(travel.x, min(travel.y, travel.z)) - environment.probePosition.xyz;
        if dot(projected, projected) > 0.000001 {
            direction = normalize(projected);
        }
    }
    let uv = skyUV(rotateSky(direction, environment.ibl.z));
    let levels = max(environment.reflectionQuality.w, 2.0);
    let layer = roughness * (levels - 1.0);
    let lower = floor(layer);
    let upper = min(lower + 1.0, levels - 1.0);
    let texels = f32(textureDimensions(prefilteredEnvironment, 0).y) / levels;
    let y = clamp(uv.y, 0.5 / texels, 1.0 - 0.5 / texels);
    let a = textureSample(prefilteredEnvironment, iblSampler, vec2f(uv.x, (lower + y) / levels)).rgb;
    let b = textureSample(prefilteredEnvironment, iblSampler, vec2f(uv.x, (upper + y) / levels)).rgb;
    return mix(a, b, layer - lower) * environment.ibl.y;
}

fn composite(color: vec3f, position: vec3f, skyAmount: f32, isSky: bool, input: FullscreenVertex) -> vec4f {
    @if(ADA_PROCEDURAL_COMPOSITE) return vec4f(presentColor(color, input.uv, input.position.xy), 1.0);
    @if(!ADA_PROCEDURAL_COMPOSITE) {
        var shaded = color;
        if atmosphereActive() && !isSky {
            shaded = applyAerialPerspective(color, position, input.uv);
        }
        let fogged = applyFog(shaded, position, skyAmount, isSky, input.uv);
        return vec4f(presentColor(fogged, input.uv, input.position.xy), 1.0);
    }
}

@fragment
fn ssr_fragment(input: FullscreenVertex) -> @location(0) vec4f {
    let uv = input.uv;
    let surface = sampleAt(normalRoughness, gBufferSampler, uv);
    let positionMetallic = sampleAt(viewPositionMetallic, gBufferSampler, uv);
    let position = positionMetallic.xyz;
    let foreground = sampleAt(sceneColor, linearSampler, uv);
    if length(surface.xyz) < 0.1 || length(position) < 0.0001 {
        let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
        let viewFar = environment.inverseProjection * vec4f(ndc, 1.0, 1.0);
        let viewRay = normalize(viewFar.xyz / viewFar.w);
        // The HDR scene holds premultiplied transparent geometry and particles at sky pixels.
        var displayedSky = sampleSky(viewRay, true);
        @if(!ADA_PROCEDURAL_COMPOSITE) if cloudsActive() {
            displayedSky = applyClouds(displayedSky, uv);
        }
        let skyWithForeground = foreground.rgb + displayedSky * (1.0 - clamp(foreground.a, 0.0, 1.0));
        return composite(skyWithForeground, viewRay * 1000.0, environment.fogRange.x, true, input);
    }

    let normal = normalize(surface.xyz);
    @if(!ADA_PROCEDURAL_COMPOSITE) let occlusionSample = ambientOcclusion(uv, position, normal);
    @if(ADA_PROCEDURAL_COMPOSITE) let ao = 1.0;
    @if(!ADA_PROCEDURAL_COMPOSITE) let ao = occlusionSample.x;
    @if(!ADA_PROCEDURAL_COMPOSITE) let indirect = sampleAt(indirectImage, linearSampler, uv).rgb;
    let roughness = clamp(surface.w, 0.04, 1.0);
    let metallic = clamp(positionMetallic.w, 0.0, 1.0);
    let viewDirection = normalize(position);
    let reflectionDirection = normalize(reflect(viewDirection, normal));
    var specularAO = ao;
    @if(ADA_PROCEDURAL_COMPOSITE) let baseColor = max(foreground.rgb, vec3f(0.0));
    @if(!ADA_PROCEDURAL_COMPOSITE) var baseColor = max(foreground.rgb - indirect * (1.0 - ao), vec3f(0.0));
    @if(ADA_CORTAO_BENT_NORMALS && !ADA_PROCEDURAL_COMPOSITE) if environment.diffuseGI.w > 0.5 && dot(occlusionSample.yzw, occlusionSample.yzw) > 0.5 {
        // Bent normals: the diffuse image-based light is looked up along the open direction instead of the surface
        // normal, and the reflection is occluded by what its own lobe sees. The specular part of the ambient light is
        // what remains of the indirect buffer after the diffuse part.
        let bent = occlusionSample.yzw;
        let worldNormal = normalize((environment.inverseView * vec4f(normal, 0.0)).xyz);
        let worldBent = normalize((environment.inverseView * vec4f(bent, 0.0)).xyz);
        let irradianceNormal = textureSampleLevel(irradianceImage, iblSampler, skyUV(rotateSky(worldNormal, environment.ibl.z)), 0.0).rgb;
        let irradianceBent = textureSampleLevel(irradianceImage, iblSampler, skyUV(rotateSky(worldBent, environment.ibl.z)), 0.0).rgb;
        let diffuseSurface = sampleAt(diffuseSurfaceImage, gBufferSampler, uv).rgb * environment.ibl.y / PI;
        let diffuseNormal = diffuseSurface * irradianceNormal;
        let diffuseBent = diffuseSurface * irradianceBent;
        specularAO = specularOcclusion(ao, bent, reflectionDirection, roughness);
        let specular = max(indirect - diffuseNormal, vec3f(0.0));
        baseColor = max(foreground.rgb - indirect + specular * specularAO + diffuseBent * ao, vec3f(0.0));
    }
    @if(!ADA_PROCEDURAL_COMPOSITE) {
        baseColor += sampleDiffuseGI(uv, position, normal) * ao;
        if environment.ibl.x > 0.5 {
            if environment.quality.w > 0.5 && environment.reflection.x > 0.5 && environment.reflectionQuality.y > 0.0 {
                let response = sampleAt(reflectionResponse, gBufferSampler, uv).rgb * specularAO;
                if max(response.r, max(response.g, response.b)) > MINIMUM_TRACED_REFLECTIVITY {
                    let hit = traceReflection(position + normal * environment.reflection.w, reflectionDirection);
                    if hit.visible {
                        let weight = edgeVisibility(hit.uv) * clamp(environment.reflectionQuality.y, 0.0, 1.0);
                        let previous = probeReflection(position, reflectionDirection, roughness);
                        baseColor = max(baseColor + (blurredScene(hit.uv, roughness) - previous) * response * weight, vec3f(0.0));
                    }
                }
            }
            return composite(baseColor, position, 1.0, false, input);
        }
        // Baked diffuse light already supplies ambient illumination.
        if environment.diffuseGI.z > 0.5 {
            return composite(baseColor, position, 1.0, false, input);
        }
    }
    let sky = sampleSkyReflection(reflectionDirection, roughness, input.position.xy);
    let fresnel = pow(1.0 - clamp(dot(-viewDirection, normal), 0.0, 1.0), 5.0);
    var reflectivity = mix(0.04, 1.0, metallic) * mix(1.0, fresnel, 0.35);
    reflectivity *= (1.0 - roughness * 0.7) * environment.reflectionQuality.y;
    var reflectedColor = sky;
    var visibility = 0.0;
    if environment.reflection.x > 0.5 && reflectivity * specularAO > MINIMUM_TRACED_REFLECTIVITY {
        let hit = traceReflection(position + normal * environment.reflection.w, reflectionDirection);
        if hit.visible {
            reflectedColor = blurredScene(hit.uv, roughness);
            visibility = edgeVisibility(hit.uv);
        }
    }
    let ambient = sampleSky(normal, false) * (0.035 + 0.035 * (1.0 - roughness));
    let reflectionResult = mix(sky, reflectedColor, visibility);
    return composite(baseColor + (ambient + reflectionResult * reflectivity) * ao, position, 1.0, false, input);
}
