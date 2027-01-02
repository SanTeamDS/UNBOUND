shader_type spatial;
render_mode world_vertex_coords, depth_draw_never;

uniform sampler2D basins : filter_linear, repeat_enable;
uniform float period;
uniform float wet;
uniform float rainfall;
uniform vec4 wakes[12];
uniform vec2 travel[12];
uniform bool wake_active;
uniform vec4 wake_bounds;
uniform float wake_clock;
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
		// Keep the normal normalization outside the branch even on flat water.
		float ring = 0.0;
		if (abs(wave) < 6.0) {
			ring = sin(wave) * (1.0 - smoothstep(0.0, 6.0, abs(wave))) * (1.0 - age);
		}
		vec3 slope = vec3(delta.x, 0.0, delta.y) / max(0.01, radius);
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * slope * ring * rainfall * 0.14);
	}
	float foam = 0.0;
	if (wake_active && all(greaterThanEqual(world_xz,wake_bounds.xy)) &&
			all(lessThanEqual(world_xz,wake_bounds.zw))) {
		vec2 tilt = vec2(0.0);
		for (int i=0; i<12; i++) {
			vec2 delta = world_xz - wakes[i].xy;
			float age = wake_clock - wakes[i].z;
			if (dot(delta,delta) > 3.24 || age > 0.70 || wakes[i].w <= 0.0) { continue; }
			// Sweep each impulse over the tire travel since the last sample.
			vec2 path = travel[i];
			float along = clamp(-dot(delta,path)/max(dot(path,path),0.001),0.0,1.0);
			delta += path * along;
			float r = length(delta);
			float phase = (r - (age+along*0.10)*1.12 - 0.08) * 26.0;
			// Outside this support both foam and normal contributions vanish.
			if (abs(phase) >= 5.5) { continue; }
			float weight = wakes[i].w * (1.0-smoothstep(0.08,0.70,age)) * (1.0-smoothstep(0.1,5.5,abs(phase)));
			tilt += delta / max(0.04,r) * weight * sin(phase);
			foam += weight * (0.25 + 0.23 * cos(phase));
		}
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX)*vec3(tilt.x,0.,tilt.y)*0.17);
	}
	ALBEDO = vec3(0.022, 0.035, 0.047) + min(foam,1.0)*vec3(0.09,0.11,0.12);
	ROUGHNESS = mix(0.22, 0.055, pool);
	SPECULAR = 0.42;
	ALPHA = smoothstep(0.0, 0.4, depth_mm) * mix(0.68, 0.91, pool);
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	// The opaque pavement carries SSR. Overlay only the moving water and
	// absorption, keeping the aggregate visible through shallow edges.
	float disturbance = min(1.0, foam + rainfall * 0.35);
	ALPHA = smoothstep(0.0, 1.8, depth_mm) * (0.10 + 0.16*pool + 0.27*disturbance);
#endif
}
