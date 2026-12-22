// Copies the refreshed radiance of the bricks of one level into its volume, clears the volume, or clears the bricks.

struct Params {
    // x: 0 to store the results, 1 to clear the volume, 2 to clear the bricks; y: first slot of the level in the results.
    clear: vec4f,
}

struct Brick {
    storage: vec4i,
    coordinate: vec4i,
}

@group(0) @binding(0) var radianceVolume: texture_storage_3d<rgba16float, write>;
@group(0) @binding(1) var<storage, read> bricks: array<Brick>;
@group(0) @binding(2) var<storage, read> results: array<vec4f>;
@group(0) @binding(3) var<uniform> params: Params;

@compute @workgroup_size(4, 4, 4)
fn surface_cache_store(
    @builtin(workgroup_id) group: vec3u,
    @builtin(local_invocation_id) local: vec3u
) {
    if params.clear.x > 0.5 && params.clear.x < 1.5 {
        textureStore(radianceVolume, vec3i(group * 4u + local), vec4f(0.0));
        return;
    }
    let part = vec3u(group.x & 1u, (group.x >> 1u) & 1u, (group.x >> 2u) & 1u);
    let cell = part * 4u + local;
    let brick = bricks[group.y];
    if params.clear.x > 1.5 {
        textureStore(radianceVolume, brick.storage.xyz * 8 + vec3i(cell), vec4f(0.0));
        return;
    }
    textureStore(
        radianceVolume,
        brick.storage.xyz * 8 + vec3i(cell),
        results[u32(params.clear.y) + group.y * 512u + cell.x + 8u * (cell.y + 8u * cell.z)]
    );
}
