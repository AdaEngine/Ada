// Averages a 4x4 block of the accumulated sky visibility over pixels of the same surface.

@group(0) @binding(0) var inputImage: texture_2d<f32>;
@group(0) @binding(1) var outputImage: texture_storage_2d<rgba16float, write>;

fn decodeNormal(encoded: vec2f) -> vec3f {
    var normal = vec3f(encoded, 1.0 - abs(encoded.x) - abs(encoded.y));
    if normal.z < 0.0 {
        let folded = (vec2f(1.0) - abs(normal.yx)) * select(vec2f(-1.0), vec2f(1.0), normal.xy >= vec2f(0.0));
        normal = vec3f(folded, normal.z);
    }
    return normalize(normal);
}

// Each pixel holds visibility, camera distance and the octahedral surface normal.
@compute @workgroup_size(8, 8)
fn sky_visibility_filter(@builtin(global_invocation_id) id: vec3u) {
    let size = vec2i(textureDimensions(outputImage));
    let pixel = vec2i(id.xy);
    if any(pixel >= size) {
        return;
    }
    let center = textureLoad(inputImage, pixel, 0);
    let normal = decodeNormal(center.ba);
    let tolerance = 0.05 * center.g + 0.05;
    var sum = 0.0;
    var count = 0.0;
    for (var y = -2; y < 2; y += 1) {
        for (var x = -2; x < 2; x += 1) {
            let neighbor = textureLoad(inputImage, clamp(pixel + vec2i(x, y), vec2i(0), size - vec2i(1)), 0);
            if abs(neighbor.g - center.g) < tolerance && dot(decodeNormal(neighbor.ba), normal) > 0.9 {
                sum += neighbor.r;
                count += 1.0;
            }
        }
    }
    var visibility = center.r;
    if count > 0.0 {
        visibility = sum / count;
    }
    textureStore(outputImage, pixel, vec4f(visibility, center.gba));
}
