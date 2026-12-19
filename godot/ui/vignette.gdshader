shader_type canvas_item;
// Blood-red screen edges for the hurt flash and the low-health pulse.
uniform float strength = 0.0;
void fragment() {
	vec2 d = UV - 0.5;
	float v = smoothstep(0.32, 0.75, length(d * vec2(1.0, 0.8)));
	COLOR = vec4(0.45, 0.0, 0.0, v * strength * 0.85);
}
