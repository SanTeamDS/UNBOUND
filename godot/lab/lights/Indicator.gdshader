shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

void fragment() {
	// A bright core with a soft fringe even when viewport glow is disabled.
	vec2 p = vec2(max(0.0, abs(UV.x - 0.5) - 0.43) * 4.0, UV.y);
	float d = length(p);
	float aa = clamp(fwidth(d), 0.015, 0.35);
	float core = 1.0 - smoothstep(0.18 - aa, 0.18 + aa, d);
	float glow = 0.48 * exp(-4.2 * d) * (1.0 - smoothstep(0.5, 1.0, d));
	ALBEDO = vec3(1.0, 0.19, 0.003) * (1.6 + 2.8 * core);
	ALPHA = mix(glow, 1.0, core);
}
