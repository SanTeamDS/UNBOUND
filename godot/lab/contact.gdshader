shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform float strength = 0.6;

void fragment() {
	vec2 p = abs(UV - 0.5) * vec2(3.2, 5.9);
	vec2 q = max(p - vec2(0.52, 1.48), vec2(0.0));
	float body = 1.0 - smoothstep(0.05, 0.92, length(q));
	vec2 wheel = (p - vec2(0.85, 1.34)) / vec2(0.35, 0.50);
	float tire = 1.0 - smoothstep(0.12, 1.0, length(wheel));
	ALBEDO = vec3(0.006, 0.009, 0.015);
	ALPHA = min(0.94, strength * (1.36 * body + 1.5 * tire));
}
