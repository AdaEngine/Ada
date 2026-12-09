// Debug views of dynamic global illumination: the scene distance field as the cones see it, the traced sky
// visibility, the colour and the light that the surface cache holds, and the indirect light that reaches the image.

import package::fullscreen::{FullscreenVertex, fullscreenVertex};

const LEVELS: i32 = 4;
const RESOLUTION: i32 = 128;
const STEPS: i32 = 128;
const RANGE: f32 = 60.0;

struct Debug {
    inverseViewProjection: mat4x4f,
    // xyz: camera position, w: 1 shows the distance field, 2 the sky visibility, 3 the cached colour,
    // 4 the cached light, 5 the indirect light and 6 the screen probes marked on it.
    camera: vec4f,
    // The camera viewport in output pixels.
    viewport: vec4f,
    // The camera viewport in render pixels, which the visibility texture halves.
    renderViewport: vec4f,
    // xyz: first voxel covered by the level; w: voxel size.
    levels: array<vec4f, 4>,
}

@group(0) @binding(0) var level0: texture_3d<f32>;
@group(0) @binding(1) var level1: texture_3d<f32>;
@group(0) @binding(2) var level2: texture_3d<f32>;
@group(0) @binding(3) var level3: texture_3d<f32>;
@group(0) @binding(4) var visibilityImage: texture_2d<f32>;
@group(0) @binding(5) var<uniform> settings: Debug;
@group(0) @binding(6) var albedo0: texture_3d<f32>;
@group(0) @binding(7) var albedo1: texture_3d<f32>;
@group(0) @binding(8) var albedo2: texture_3d<f32>;
@group(0) @binding(9) var albedo3: texture_3d<f32>;
@group(0) @binding(10) var radiance0: texture_3d<f32>;
@group(0) @binding(11) var radiance1: texture_3d<f32>;
@group(0) @binding(12) var radiance2: texture_3d<f32>;
@group(0) @binding(13) var radiance3: texture_3d<f32>;

@vertex
fn global_illumination_debug_vertex(@builtin(vertex_index) index: u32) -> FullscreenVertex {
    return fullscreenVertex(index);
}

fn voxelDistance(level: i32, cell: vec3i) -> f32 {
    let wrapped = cell & vec3i(RESOLUTION - 1);
    switch level {
        case 0: { return textureLoad(level0, wrapped, 0).x; }
        case 1: { return textureLoad(level1, wrapped, 0).x; }
        case 2: { return textureLoad(level2, wrapped, 0).x; }
        default: { return textureLoad(level3, wrapped, 0).x; }
    }
}

fn levelAt(position: vec3f) -> i32 {
    for (var level = 0; level < LEVELS; level += 1) {
        let window = settings.levels[level];
        let grid = position / window.w - window.xyz;
        if all(grid >= vec3f(1.0)) && all(grid < vec3f(f32(RESOLUTION) - 1.0)) {
            return level;
        }
    }
    return -1;
}

fn sceneDistance(level: i32, position: vec3f) -> f32 {
    let grid = position / settings.levels[level].w - vec3f(0.5);
    let base = floor(grid);
    let t = grid - base;
    let cell = vec3i(base);
    let near = mix(
        mix(voxelDistance(level, cell), voxelDistance(level, cell + vec3i(1, 0, 0)), t.x),
        mix(voxelDistance(level, cell + vec3i(0, 1, 0)), voxelDistance(level, cell + vec3i(1, 1, 0)), t.x),
        t.y
    );
    let far = mix(
        mix(voxelDistance(level, cell + vec3i(0, 0, 1)), voxelDistance(level, cell + vec3i(1, 0, 1)), t.x),
        mix(voxelDistance(level, cell + vec3i(0, 1, 1)), voxelDistance(level, cell + vec3i(1, 1, 1)), t.x),
        t.y
    );
    return mix(near, far, t.z);
}

fn albedoTexel(level: i32, cell: vec3i) -> vec4f {
    let wrapped = cell & vec3i(RESOLUTION - 1);
    switch level {
        case 0: { return textureLoad(albedo0, wrapped, 0); }
        case 1: { return textureLoad(albedo1, wrapped, 0); }
        case 2: { return textureLoad(albedo2, wrapped, 0); }
        default: { return textureLoad(albedo3, wrapped, 0); }
    }
}

fn radianceTexel(level: i32, cell: vec3i) -> vec4f {
    let wrapped = cell & vec3i(RESOLUTION - 1);
    switch level {
        case 0: { return textureLoad(radiance0, wrapped, 0); }
        case 1: { return textureLoad(radiance1, wrapped, 0); }
        case 2: { return textureLoad(radiance2, wrapped, 0); }
        default: { return textureLoad(radiance3, wrapped, 0); }
    }
}

// What the surface cache holds at the first surface along a ray: the colour of the surface, or the light stored
// for it. The cached voxel nearest to the hit is used. Rays that miss, and surfaces without cache data, are dark blue.
fn cache(direction: vec3f, light: bool) -> vec3f {
    var travelled = 0.0;
    for (var i = 0; i < STEPS; i += 1) {
        let position = settings.camera.xyz + direction * travelled;
        let level = levelAt(position);
        if level < 0 {
            break;
        }
        let voxel = settings.levels[level].w;
        let distance = sceneDistance(level, position);
        if distance < 0.5 * voxel {
            let base = vec3i(floor(position / voxel));
            var best = vec4f(0.0);
            for (var z = -1; z <= 1; z += 1) {
                for (var y = -1; y <= 1; y += 1) {
                    for (var x = -1; x <= 1; x += 1) {
                        let cell = base + vec3i(x, y, z);
                        var texel = albedoTexel(level, cell);
                        if light {
                            texel = radianceTexel(level, cell);
                        }
                        if texel.a > best.a {
                            best = texel;
                        }
                    }
                }
            }
            if best.a < 0.05 {
                return vec3f(0.0, 0.0, 0.25);
            }
            if light {
                let radiance = best.rgb / best.a;
                // Compressed, so that bright emitters and dim bounces both show.
                return radiance / (vec3f(1.0) + radiance);
            }
            return best.rgb;
        }
        travelled += max(distance, 0.5 * voxel);
        if travelled > RANGE {
            break;
        }
    }
    return vec3f(0.0, 0.0, 0.25);
}

// A surface of the field is shaded by its gradient, so that its shape can be read; a miss is dark blue.
fn field(direction: vec3f) -> vec3f {
    var travelled = 0.0;
    for (var i = 0; i < STEPS; i += 1) {
        let position = settings.camera.xyz + direction * travelled;
        let level = levelAt(position);
        if level < 0 {
            break;
        }
        let voxel = settings.levels[level].w;
        let distance = sceneDistance(level, position);
        if distance < 0.5 * voxel {
            let x = vec3f(voxel, 0.0, 0.0);
            let y = vec3f(0.0, voxel, 0.0);
            let z = vec3f(0.0, 0.0, voxel);
            let gradient = vec3f(
                sceneDistance(level, position + x) - sceneDistance(level, position - x),
                sceneDistance(level, position + y) - sceneDistance(level, position - y),
                sceneDistance(level, position + z) - sceneDistance(level, position - z)
            );
            let normal = select(-direction, normalize(gradient), dot(gradient, gradient) > 1.0e-10);
            let shade = 0.25 + 0.75 * abs(dot(normal, direction));
            return vec3f(shade);
        }
        travelled += max(distance, 0.5 * voxel);
        if travelled > RANGE {
            break;
        }
    }
    return vec3f(0.0, 0.0, 0.25);
}

@fragment
fn global_illumination_debug_fragment(input: FullscreenVertex) -> @location(0) vec4f {
    let uv = (input.position.xy - settings.viewport.xy) / settings.viewport.zw;
    if settings.camera.w > 1.5 && (settings.camera.w < 2.5 || settings.camera.w > 4.5) {
        let size = vec2i(textureDimensions(visibilityImage));
        let renderPixel = settings.renderViewport.xy + uv * settings.renderViewport.zw;
        let pixel = clamp(vec2i(renderPixel) / 2, vec2i(0), size - vec2i(1));
        let value = textureLoad(visibilityImage, pixel, 0);
        if settings.camera.w > 4.5 {
            // The indirect light, or the probes marked on it, compressed like the cached light.
            return vec4f(value.rgb / (vec3f(1.0) + value.rgb), 1.0);
        }
        return vec4f(vec3f(value.x), 1.0);
    }
    let far = settings.inverseViewProjection * vec4f(uv * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0), 0.5, 1.0);
    let direction = normalize(far.xyz / far.w - settings.camera.xyz);
    if settings.camera.w > 2.5 {
        return vec4f(cache(direction, settings.camera.w > 3.5), 1.0);
    }
    return vec4f(field(direction), 1.0);
}
