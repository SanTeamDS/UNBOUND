shader_type spatial;
uniform sampler2D road_noise : repeat_enable, filter_linear_mipmap_anisotropic;
uniform int surface_detail = 1;
uniform sampler2D basins : repeat_enable, filter_linear;
uniform bool course;
uniform bool night;
uniform float wet;
uniform float rain;
uniform int quality;
uniform mat4 to_car;
uniform vec3 lights;
uniform int vehicle_id = 0;
varying float elevation;
varying vec2 world;

void vertex() {
	vec3 pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world = pos.xz;
	elevation = pos.y;
}

// Filter each axis separately so longitudinal lines survive at grazing angles.
float grid(vec2 p, float width, vec2 footprint) {
	vec2 dist = abs(fract(p + 0.5) - 0.5);
	vec2 stroke = max(vec2(width), footprint);
	vec2 aa = footprint * 0.65;
	vec2 line = 1.0 - smoothstep(stroke * 0.5 - aa, stroke * 0.5 + aa, dist);
	line *= width / stroke;
	line *= 1.0 - smoothstep(vec2(0.18), vec2(0.5), footprint);
	return max(line.x, line.y);
}

// A seeded expanding ring per cell. Fade before the pattern aliases.
vec2 rings(vec2 p, float time) {
	vec2 cell = floor(p);
	vec3 h = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	h = fract((h.xxy + h.yzz) * h.zyx);
	vec2 d = fract(p) - 0.5 + (h.xy - 0.5) * 0.36;
	float age = fract(time + h.z);
	float r = length(d);
	float band = (r - age * 0.31) * 44.0;
	return d / max(r, 0.001) * sin(band * 2.0) * max(0.0, 1.0 - abs(band)) * (1.0 - age);
}

// Ray through a soft ellipsoid. The chord fades continuously at the outline.
vec2 silhouette(vec3 p, vec3 dir, vec3 radii) {
	vec3 d = dir / radii;
	vec3 o = p / radii;
	float k = 1.0 / dot(d, d);
	float mid = max(0.0, -dot(o, d) * k);
	vec3 closest = o + mid * d;
	float chord = max(0.0, 1.0 - dot(closest, closest));
	return vec2(mid - sqrt(chord * k), smoothstep(0.0, 0.46, chord));
}
void fragment() {
	vec2 dx = dFdx(world);
	vec2 dy = dFdy(world);
	vec2 pixel = max(sqrt(dx * dx + dy * dy), vec2(0.00001));
	vec3 base = COLOR.rgb;
	if (!course) {
		float fine = grid(world, 0.016, pixel);
		float major = grid(world * 0.1, 0.0045, pixel * 0.1);
		float ink = max(0.59 * fine, 0.86 * major);
		base = mix(vec3(0.29, 0.31, 0.335), vec3(0.035, 0.05, 0.072), ink);
	}
	ALBEDO = base;
	ROUGHNESS = course ? 0.86 : 0.78;
	SPECULAR = course ? 0.5 : 0.32;
	// Dry scenes have no weather noise texture. Filter mineral grains
	// by the larger screen footprint before they can alias at grazing angles.
	float span = max(pixel.x,pixel.y);
	if (surface_detail > 0 && span < 0.12) {
		vec2 p = world * 4.0;
		float mottling = sin(p.x + sin(p.y*1.6)) * sin(p.y*1.37 + sin(p.x*2.7));
		float relief = 0.032 * mottling * (1.0-smoothstep(0.045,0.12,span));
		if (surface_detail == 2 && span < 0.024) {
			vec2 cells = world * 22.0;
			vec3 seed = fract(floor(cells).xyx * vec3(0.1031,0.0973,0.13787));
			seed += dot(seed,seed.yzx+19.19);
			float grain = fract((seed.x+seed.y)*seed.z)-0.5;
			float falloff = 1.0-smoothstep(0.005,0.024,span);
			relief += grain * falloff * (1.0-smoothstep(0.14,0.5,length(fract(cells)-0.5))) * 0.22;
		}
		ALBEDO *= 1.0 + relief * (course ? 1.7 : 0.65);
		ROUGHNESS = clamp(ROUGHNESS - 0.035 * (1.0-smoothstep(0.045,0.12,span)) + relief,0.55,1.0);
	}
	if (wet > 0.0) {
		vec3 n = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
		float level_mask = smoothstep(0.94, 0.999, n.y);
		float field = texture(road_noise, world * 0.061).r;
		vec2 grain = vec2(texture(road_noise, world * 0.41).r, texture(road_noise, world.yx * 0.57).r) - 0.5;
		field += grain.x * 0.24;
		float pool = level_mask * smoothstep(0.77, 0.91, field + wet * 0.39) * smoothstep(0.0, 0.48, wet);
		float depth_mm = 16.0 * max(0.0, texture(basins, world / 128.0).r + wet - 1.0) * level_mask;
		float deep = smoothstep(0.0, 9.0, depth_mm);
		pool = max(pool * 0.7, smoothstep(0.0, 2.0, depth_mm));
		float film = wet * (0.62 + 0.38 * field);
		float gloss = mix(film * 0.7, 1.0, pool);
		vec2 slope = grain * mix(0.13, 0.058, pool);
		float detail = 1.0 - smoothstep(0.025, 0.09, max(pixel.x, pixel.y));
		if (rain > 0.0 && detail > 0.0) {
			vec2 ripple = rings(world * 1.6, TIME * 1.8);
			if (quality >= 1) { ripple += rings(world.yx * 2.3 + 0.37, TIME * 2.2).yx; }
			if (quality >= 2) { ripple += rings(world * 3.2 + 0.83, TIME * 2.6); }
			slope += ripple * rain * detail * (0.08 + 0.16 * pool);
		}
		n = normalize(n + vec3(slope.x, 0.0, slope.y) * level_mask * wet);
		NORMAL = (VIEW_MATRIX * vec4(n, 0.0)).xyz;
		ROUGHNESS = mix(ROUGHNESS, mix(0.34, 0.115, pool), min(1.0, film + pool));
		SPECULAR = mix(SPECULAR, 0.78, gloss);
		ALBEDO *= 1.0 - film * 0.38 - pool * 0.37 - deep * 0.14;
		vec3 p = (to_car * vec4(world.x, elevation, world.y, 1.0)).xyz;
		if (level_mask > 0.9 && dot(p,p) < 225.0) {
			vec3 dir = mat3(to_car) * reflect(mat3(INV_VIEW_MATRIX) * (-VIEW), n);
			vec2 body = silhouette(p - vec3(0.0, 0.53, 0.0), dir, vec3(1.13, 0.49, 2.45));
			vec2 roof = silhouette(p - vec3(0.0, 0.86, 0.16), dir, vec3(0.86, 0.51, 1.43));
			if (vehicle_id == 2) {
				body = silhouette(p - vec3(0.0,1.07,0.0),dir,vec3(1.2,0.8,2.4));
				roof = silhouette(p - vec3(0.0,1.94,0.46),dir,vec3(1.06,0.65,1.66));
			}
			float opacity = max(body.y, roof.y);
			if (opacity > 0.0) {
				vec3 q = p + dir * body.x;
				float mask = opacity * (0.13 * film + 0.56 * pool);
				ALBEDO *= 1.0 - mask;
				SPECULAR *= 1.0 - mask;
				float axle = length(vec2(abs(q.z),q.y) - (vehicle_id == 2 ? vec2(1.50,0.56) : vec2(1.34,0.43)));
				float tyre = smoothstep(0.56, 0.83, abs(q.x)) * (1.0 - smoothstep(0.38, 0.54, axle));
				float stripe = 1.0 - smoothstep(0.09, 0.18, abs(q.x));
				if (vehicle_id != 0) stripe = 0.0;
				float enamel = smoothstep(0.21, 0.50, q.y) * (1.0 - 0.9 * max(stripe, tyre));
				vec3 paint = night ? vec3(0.006, 0.005, 0.004) : vec3(0.26, 0.075, 0.011);
				if (!night && vehicle_id == 2) paint = vec3(0.045,0.075,0.051);
				if (!night && vehicle_id == 1) paint = vec3(0.012,0.052,0.14);
				EMISSION += paint * mask * enamel * body.y;
			}
			float tail = 0.023 * lights.x + 0.29 * lights.y;
			vec3 anchor = p.z < 0.0 ? vec3(0.613,0.62,2.14) : vec3(0.59,0.88,2.0);
			if (vehicle_id == 2) anchor = p.z < 0.0 ? vec3(0.76,1.39,2.36) : vec3(0.88,1.51,2.16);
			if (vehicle_id == 1) anchor = p.z < 0.0 ? vec3(0.60,0.84,1.96) : vec3(0.79,0.88,1.85);
			vec2 lamp = abs(p.xz + dir.xz * (anchor.y - p.y) / max(dir.y, 0.055));
			vec2 delta = (lamp - anchor.xz) * vec2(5.2, 1.95);
			float beam = gloss * gloss * smoothstep(1.95, 2.48, abs(p.z)) / (1.0 + dot(delta, delta));
			if (p.z < 0.0) {
				EMISSION += vec3(0.76, 0.89, 1.0) * beam * lights.x * (night ? 2.1 : 1.5);
			} else {
				EMISSION += vec3(1.0, 0.018, 0.003) * beam * tail;
				EMISSION += vec3(0.78, 0.88, 1.0) * beam * lights.z * 0.34;
			}
		}
	}
}
