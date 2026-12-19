shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// Ground warning for a dragon attack. Visible from the start (0.2), fills outward as the attack winds up.
uniform vec3 color : source_color = vec3(1.0, 0.23, 0.1);
uniform float progress = 0.0;
uniform float inner = 0.0;      // ring hole, as a fraction of the radius
uniform float half_angle = 3.2; // cone half width in radians (>= PI means full circle)
uniform float time = 0.0;
varying vec3 vpos;
void vertex() { vpos = VERTEX; }
void fragment() {
	vec2 q = vpos.xz;          // mesh is a unit-radius quad scaled by the node
	float r = length(q);
	float a = abs(atan(q.x, q.y));
	if (r > 1.0 || r < inner || a > half_angle) discard;
	float fill = step(r, max(inner, progress));
	float edge = smoothstep(0.94, 1.0, r) + (half_angle < 3.1 ? smoothstep(half_angle - 0.04, half_angle, a) : 0.0);
	float pulse = 0.85 + 0.15 * sin(time * 12.0);
	ALBEDO = color;
	ALPHA = clamp((0.2 + fill * 0.26 + edge * 0.5) * pulse, 0.0, 1.0);
	ALBEDO *= ALPHA * 1.6;
}
