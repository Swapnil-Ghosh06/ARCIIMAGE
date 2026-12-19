shader_type spatial;
// Scorched crater floor: dark broken rock with glowing lava seams that pulse.
uniform sampler2D rock_noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D crack_noise : repeat_enable, filter_linear_mipmap;
uniform vec3 lava : source_color = vec3(1.0, 0.36, 0.08);
uniform float crack_width = 0.035;
uniform float radius = 28.0;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 uv = wpos.xz;
	float rock = texture(rock_noise, uv * 0.045).r;
	float n = texture(crack_noise, uv * 0.018).r;
	float seam = 1.0 - smoothstep(0.0, crack_width, abs(n - 0.5));
	float r = length(wpos.xz - vec2(0.0, 0.0)) / radius;
	seam *= smoothstep(1.0, 0.55, r);                  // seams fade out toward the walls
	float pulse = 0.8 + 0.2 * sin(TIME * 1.7 + n * 20.0);
	ALBEDO = mix(vec3(0.055, 0.042, 0.036), vec3(0.13, 0.1, 0.085), rock);
	ROUGHNESS = 0.92;
	EMISSION = lava * seam * 2.6 * pulse;
}
