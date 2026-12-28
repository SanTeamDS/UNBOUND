shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;
uniform float strength = 1.0;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * vec2(0.91,0.42);
	p.x = max(0.0, abs(p.x) - 0.19);
	float d = length(p);
	float glow = 0.38 * exp(-32.0*d) + 0.09 * exp(-13.0*d);
	ALBEDO = vec3(1.0,0.012,0.002);
	ALPHA = strength * glow * (1.0 - smoothstep(0.12,0.205,d)) * smoothstep(0.02,0.56,dot(NORMAL,VIEW));
}
