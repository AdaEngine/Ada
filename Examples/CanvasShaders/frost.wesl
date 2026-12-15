// @param amount float 1

fn sprite(uv: vec2f, tint: vec4f) -> vec4f {
    let c = sample_sprite(uv) * tint;
    let ice = vec3f(0.20, 0.85, 1.0);
    let strength = 0.65;
    return vec4f(mix(c.rgb, ice, strength * amount()), c.a);
}
