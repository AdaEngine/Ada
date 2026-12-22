// @param amount float 1
fn effect(uv: vec2f) -> vec4f {
    let color = scene(uv);
    let gray = dot(color.rgb, vec3f(0.299, 0.587, 0.114));
    return vec4f(mix(color.rgb, vec3f(gray), clamp(amount(), 0.0, 1.0)), color.a);
}
