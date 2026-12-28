import ada_engine::view::projectPosition;
import package::sprite_surface::{SpriteVertex, shadeSprite};

@vertex
fn sprite_run_vertex(
    @location(0) corner: vec3f,
    @location(1) uv: vec2f,
    @location(2) rect: vec4f,
    @location(3) color: vec4f,
) -> SpriteVertex {
    let origin = rect.xy - rect.zw * 0.5;
    let position = vec4f(origin + corner.xy * rect.zw, corner.z, 1.0);
    return SpriteVertex(projectPosition(position), color, uv);
}

@fragment
fn sprite_run_fragment(input: SpriteVertex) -> @location(0) vec4f {
    return shadeSprite(input);
}
