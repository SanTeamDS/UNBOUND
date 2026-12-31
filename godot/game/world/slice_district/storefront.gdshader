shader_type spatial;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D grime : filter_linear_mipmap, repeat_enable;
uniform bool lights_on;
uniform bool night;
uniform float wetness;
uniform int detail;

varying flat vec2 tile;
varying flat float seed;
varying flat vec3 lamp;
varying vec3 ray;

void vertex() {
	float id = INSTANCE_CUSTOM.r;
	tile = vec2(mod(id, 4.0), floor(id * 0.25));
	seed = INSTANCE_CUSTOM.g;
	// Transform a camera ray to the unit quad, including nonuniform pane size.
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 dir = world - CAMERA_POSITION_WORLD;
	vec3 x = MODEL_MATRIX[0].xyz;
	vec3 y = MODEL_MATRIX[1].xyz;
	ray = vec3(dot(dir, x) / dot(x,x), -dot(dir, y) / dot(y,y), -dot(dir, MODEL_MATRIX[2].xyz));
	float occupied = step(id < 5.0 ? 0.12 : 0.46, seed);
	vec3 bulb = mix(vec3(1.0, 0.57, 0.26), vec3(0.73, 0.86, 1.0), fract(seed * 7.3));
	lamp = lights_on ? occupied * bulb * (1.1 + fract(seed * 13.7)) : vec3(0.0);
}

void fragment() {
	// First exit from a box behind the pane. Reproject onto the atlas's
	// original perspective so the ceiling and side walls meet the shelves.
	vec2 p = UV - 0.5;
	vec2 slope = ray.xy / max(ray.z, 0.02);
	vec2 wall = (0.5 - sign(slope) * p) / max(abs(slope), vec2(0.0001));
	float depth = 1.35 + seed * 0.65;
	float t = min(depth, min(wall.x, wall.y));
	vec2 room = (p + slope * t) / (1.0 + vec2(0.28, 0.46) * (t / depth));
	float near_view = 1.0 - smoothstep(13.0, 36.0, ray.z);
	vec2 sample_uv = 0.5 + mix(p, room, near_view);
	vec3 interior = texture(atlas, (tile + clamp(sample_uv, vec2(0.009), vec2(0.991))) * vec2(0.25, 0.5)).rgb;

	float edge = max(abs(p.x), abs(p.y));
	float dust = smoothstep(0.40, 0.50, edge) * 0.23;
	if (detail > 0 && near_view > 0.0) {
		float film = texture(grime, UV * vec2(1.7, 0.47) + seed).r;
		dust += near_view * smoothstep(0.21, 0.68, film) * (0.16 + 0.26 * UV.y);
	}
	float grazing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float transmission = (1.0 - grazing * grazing * 0.8) * (1.0 - dust);
	ALBEDO = vec3(0.022, 0.041, 0.052) + vec3(0.15, 0.13, 0.10) * dust;
	// Environment specular supplies the reflection, without a second viewport.
	// Resolve the pane's micro-roughness at range. A mirror-like lobe on
	// an entire flat quad otherwise obscures the room under two headlights.
	float distant = smoothstep(5.0, 17.0, ray.z);
	ROUGHNESS = mix(0.18, 0.40, distant) + dust * 0.38 - 0.045 * wetness;
	SPECULAR = mix(0.52, 0.36, distant) + 0.04 * wetness;
	// A strip below the ceiling and softer falloff toward the sill.
	float strip = 1.0 - smoothstep(0.0, 0.24, abs(sample_uv.y - 0.23));
	float pool = 1.0 - smoothstep(0.18, 0.51, abs(p.x));
	float gain = 1.05 + pool * (0.52 + 0.85 * strip - 0.38 * UV.y);
	EMISSION = interior * transmission * (lamp * gain + (night ? vec3(0.025) : vec3(0.37 - 0.16 * wetness)));
}
