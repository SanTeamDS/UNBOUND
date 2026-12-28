shader_type spatial;
render_mode world_vertex_coords, depth_draw_never;

uniform sampler2D basins : filter_linear, repeat_enable;
uniform float period;
uniform float wet;
uniform float rainfall;
varying vec2 world_xz;

void vertex() {
	world_xz = VERTEX.xz;
	VERTEX.y += 0.001;
}

void fragment() {
	// Match WaterMap.depth_mm, including the receding edge as the road dries.
	float depth_mm = 16.0 * (texture(basins, world_xz / period).r - (1.0 - wet));
	if (depth_mm <= 0.0) {
		discard;
	}
	float pool = smoothstep(0.0, 5.0, depth_mm);
	// Sparse expanding rings perturb reflected light only, leaving the
	// contact boundary identical to the one sampled by the tires.
	if (rainfall > 0.0) {
		vec2 tile = world_xz * 1.65;
		vec2 cell = floor(tile);
		vec2 seed = fract(sin(vec2(dot(cell, vec2(41.7, 31.3)), dot(cell, vec2(23.1, 91.7)))) * 15731.7);
		vec2 delta = fract(tile) - 0.5 + (seed - 0.5) * 0.32;
		float age = fract(TIME * 1.8 + seed.x * 17.0);
		float radius = length(delta);
		float wave = (radius - age * 0.32) * 115.0;
		float ring = sin(wave) * (1.0 - smoothstep(0.0, 6.0, abs(wave))) * (1.0 - age);
		vec3 slope = vec3(delta.x, 0.0, delta.y) / max(0.01, radius);
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * slope * ring * rainfall * 0.14);
	}
	ALBEDO = vec3(0.022, 0.035, 0.047);
	ROUGHNESS = mix(0.22, 0.055, pool);
	SPECULAR = 0.42;
	ALPHA = smoothstep(0.0, 0.4, depth_mm) * mix(0.68, 0.91, pool);
}
