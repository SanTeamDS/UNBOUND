shader_type fog;
uniform float moisture;

void fog() {
	// Street spray is densest at bumper height. Taper at the district
	// boundary and above the lamps, keeping the skyline clear.
	vec2 edge = abs(UVW.xz * 2.0 - 1.0);
	float boundary = 1.0 - smoothstep(0.78, 1.0, max(edge.x, edge.y));
	float height = max(WORLD_POSITION.y - 0.35, 0.0);
	float layer = exp(-0.56 * height) * (1.0 - smoothstep(4.0, 7.0, height));
	DENSITY = moisture * boundary * layer;
	ALBEDO = vec3(0.81, 0.88, 0.98);
}
