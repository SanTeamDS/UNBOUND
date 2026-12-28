uniform int surface_detail = 1;
uniform float dirt : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

// Object-space cells with a soft border and a projected-size cutoff.
float fleck(vec3 p, float footprint) {
	vec3 h = fract(floor(p) * vec3(0.1031, 0.11369, 0.13787));
	h += dot(h, h.yzx + 19.19);
	vec3 d = fract(p) - 0.5;
	return (fract((h.x + h.y) * h.z) - 0.5) *
		(1.0 - smoothstep(0.015, 0.25, dot(d,d))) *
		(1.0 - smoothstep(0.12, 0.48, footprint));
}

float scuffs(vec3 p, float pixel) {
	float across = dot(p, vec3(0.23, 0.91, -0.34));
	float along = dot(p, vec3(0.85, -0.12, 0.51));
	float phase = across * 73.0 + 0.12 * sin(along * 29.0);
	float line = 1.0 - smoothstep(0.01, 0.065, abs(fract(phase) - 0.5));
	return line * smoothstep(0.45, 0.96, sin(along * 71.0 + floor(phase) * 13.7))
		* (1.0 - smoothstep(0.00025, 0.0012, pixel));
}
