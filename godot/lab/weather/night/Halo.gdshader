shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;
uniform float strength = 1.0;

varying float visibility;

void vertex() {
	// Use a single distance and angle for the whole quad. Near the lens,
	// parallax exposes its offset, so leave only actual lens emission.
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	float distance_sq = dot(center,center);
	float facing = dot(normalize(MODELVIEW_MATRIX[2].xyz),-center) * inversesqrt(max(distance_sq,0.0001));
	visibility = smoothstep(4.0,16.0,distance_sq) * smoothstep(0.48,0.88,facing);
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * vec2(0.91,0.42);
	p.x = max(0.0, abs(p.x) - 0.19);
	float d = length(p);
	float glow = 0.24 * exp(-38.0*d) + 0.045 * exp(-19.0*d);
	ALBEDO = vec3(1.0,0.012,0.002);
	ALPHA = strength * glow * (1.0 - smoothstep(0.12,0.205,d)) * visibility;
}
