// Same R8 depressions and world coordinates as RiversideWater and wheel samples.
uniform sampler2D basins : filter_linear, repeat_enable;
uniform float period = 128.0;
uniform float pool_level = 0.0;

float road_film(vec2 xz) {
	if (pool_level <= 0.0) { return 0.0; }
	float basin = textureLod(basins, xz / period, 0.0).r;
	float depth_mm = 16.0 * (basin + pool_level - 1.0);
	// A damp fringe outlasts standing water. Keep flat texels out at full rain.
	return smoothstep(0.0, 0.10, basin) * smoothstep(-1.6, 2.4, depth_mm);
}
