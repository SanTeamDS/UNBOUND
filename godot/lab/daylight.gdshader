shader_type sky;

uniform bool night = false;
uniform bool morning = false;
uniform float twilight : hint_range(0.0,1.0) = 0.0;
uniform float moon_weight = -1.0;
uniform float cloud_cover : hint_range(0.0,1.0) = 0.0;
uniform int detail = 1;

float hash21(vec2 p) {
	vec3 v = fract(p.xyx * 0.1031);
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

float cloud_noise(vec2 p) {
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec2 i = floor(p);
	return mix(mix(hash21(i), hash21(i + vec2(1,0)), f.x),
		mix(hash21(i + vec2(0,1)), hash21(i + vec2(1,1)), f.x), f.y);
}

void sky() {
	vec3 v = EYEDIR;
	float h = max(v.y, 0.0);
	float dark = moon_weight >= 0.0 ? moon_weight : float(night);
	vec3 sun = LIGHT0_DIRECTION;
	// Once the key light turns towards the moon, the disk sinks below the horizon.
	if (dark > 0.0 && dark < 1.0) {
		sun = normalize(vec3(morning ? -0.32557 : 0.32557, 0.08749 - 0.48 * dark, -0.94552));
	}
	float toward = max(dot(v, sun), 0.0);
	vec3 blue = mix(vec3(0.074, 0.28, 0.62), vec3(0.018, 0.07, 0.21), h);
	vec3 horizon = vec3(0.48, 0.71, 0.96);
	vec3 daylight = mix(blue, horizon, exp(-16.0 * h));
	vec3 sun_color = vec3(1.0, 0.88, 0.68);
	if (twilight > 0.0 && dark < 1.0) {
		vec3 upper = morning ? vec3(0.062,0.135,0.355) : vec3(0.058,0.045,0.19);
		vec3 band = morning ? vec3(0.61,0.23,0.26) : vec3(0.68,0.105,0.065);
		vec3 amber = morning ? vec3(1.0,0.54,0.24) : vec3(1.0,0.265,0.042);
		vec3 gradient = mix(upper, band, exp(-9.0 * h));
		gradient += amber * (0.28 + 1.2 * pow(toward, 4.0)) * exp(-23.0 * h);
		daylight = mix(daylight, gradient, twilight);
		sun_color = mix(sun_color, amber, twilight);
	}
	daylight += sun_color * (0.32 * pow(toward, 5.0)
		+ 3.2 * pow(toward, 70.0) + 22.0 * smoothstep(0.9997, 0.99996, toward));

	// Broad opposite highlight and reflected ground for the clear coat.
	if (AT_CUBEMAP_PASS) {
		// Soft sky panels provide long contour highlights on polished surfaces.
		vec2 strips = abs(vec2(v.y + 0.13*v.z-0.42,v.y-0.18*v.x-0.21));
		vec2 lobes = 1.0-smoothstep(vec2(0.022,0.013),vec2(0.068,0.046),strips);
		float banks = lobes.x*smoothstep(0.38,0.9,abs(v.x)) + lobes.y*smoothstep(0.5,0.93,abs(v.z));
		daylight += vec3(2.1,2.25,2.5)*banks*(1.0-twilight)*(1.0-cloud_cover);
		float rim = max(dot(v, normalize(vec3(-sun.x, 0.26, -sun.z))), 0.0);
		daylight += vec3(2.4, 2.85, 3.25) * (1.0 - 0.7 * twilight) * pow(rim, 7.0) * exp(-180.0 * (h - 0.3) * (h - 0.3));
		vec3 ground = mix(vec3(0.065, 0.08, 0.105), vec3(0.72, 0.74, 0.77), smoothstep(0.0, 0.6, -v.y));
		ground *= mix(vec3(1.0), vec3(0.38,0.27,0.30), twilight);
		daylight = mix(ground, daylight, smoothstep(-0.02, 0.025, v.y));
	}
	if (dark > 0.0) {
		vec3 before_night = daylight;
		vec3 moon = normalize(vec3(-0.44, 0.072, -0.87));
		float distance_to_moon = length(v - moon);
		daylight = mix(vec3(0.002,0.004,0.016), vec3(0.034,0.069,0.14), exp(-6.0*h));
		daylight += vec3(0.24,0.48,0.94) * (0.48 * exp(-15.0 * distance_to_moon)
			+ 0.8 * exp(-72.0 * distance_to_moon));
		daylight += vec3(2.2,2.8,3.8) * (1.0-smoothstep(0.014,0.016,distance_to_moon));
		if (AT_CUBEMAP_PASS) {
			float strip = exp(-60.0 * (v.y - 0.22) * (v.y - 0.22));
			daylight += vec3(0.32,0.56,0.95) * strip * pow(abs(v.x), 4.0);
			daylight += vec3(0.30,0.39,0.59) * strip * max(v.z, 0.0);
		}
		daylight = mix(before_night, daylight, dark);
	}
	if (cloud_cover > 0.0) {
		vec2 p = v.xz * 1.6 / (h + 0.16);
		float density = 0.67 * cloud_noise(p) + 0.33 * cloud_noise(p * 2.13);
		if (detail > 0) density = mix(density, cloud_noise(p * 4.45), 0.22);
		if (detail > 1) density = mix(density, cloud_noise(p * 9.3), 0.1);
		vec3 cloud = mix(vec3(0.14,0.19,0.26), vec3(0.54,0.63,0.72), density);
		cloud = mix(vec3(0.48,0.56,0.65),cloud,smoothstep(0.0,0.09,h));
		vec3 tint = mix(vec3(1.0), morning ? vec3(0.73,0.55,0.67) : vec3(0.80,0.34,0.32), twilight);
		cloud *= mix(tint, vec3(0.042,0.063,0.103), dark);
		float opacity = smoothstep(0.0,1.0,cloud_cover) * (0.92 + 0.08*density);
		daylight = mix(daylight, cloud, opacity * smoothstep(-0.1,0.0,v.y));
	}
	COLOR = daylight;
}



