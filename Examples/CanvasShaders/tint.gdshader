shader_type canvas_item;
render_mode unshaded;
uniform vec3 tint = vec3(1.0, 0.5, 0.25);
void fragment() {
    COLOR.rgb = COLOR.rgb * tint * (0.75 + 0.25 * sin(TIME));
}
