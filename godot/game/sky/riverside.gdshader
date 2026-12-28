shader_type sky;

// Linear upper hemisphere. The photographed solar core is bounded so that
// the moving directional light can supply the only disk, including at dawn.
uniform sampler2D hemisphere : filter_linear_mipmap, repeat_enable;
global uniform float riverside_wind;
uniform bool night = false;
uniform bool morning = false;
uniform float twilight = 0.0;
uniform float moon_weight = -1.0;
uniform float cloud_cover = 0.0;
uniform int detail = 1;

void sky() {
	vec3 v = EYEDIR;
	float h = max(0.0, v.y);
	float dark = moon_weight < 0.0 ? float(night) : moon_weight;
	float storm = cloud_cover;
	// Source sun (2437,479), World noon azimuth -47 degrees from +Z.
	float u = 0.7255 + atan(v.x, v.z + 1e-7) / TAU;
	float latitude = clamp(SKY_COORDS.y * 2.0 - 0.055 * sin(2.0 * PI * SKY_COORDS.y), 0.002, 0.998);
	vec3 photo = textureLod(hemisphere, vec2(u, latitude), 0.0).rgb;
	float cloud = smoothstep(0.28, 0.90, photo.r / max(photo.b, 0.001));
	vec3 sun = LIGHT0_DIRECTION;
	if (dark > 0.0) {
		sun = normalize(vec3(morning ? -0.326 : 0.326, 0.087 - 0.48 * dark, -0.946));
	}
	float facing = max(dot(v, sun), 0.0);
	float low = exp(-7.0*h);
	vec3 day = min(photo, vec3(1.55)) * vec3(0.87, 0.96, 1.08);
	vec3 amber = morning ? vec3(1.0,0.52,0.24) : vec3(1.0,0.28,0.065);
	vec3 dusk = mix(vec3(0.045,0.073,0.19), vec3(0.73,0.24,0.14), low);
	dusk += amber * (0.25 + 2.4 * pow(facing, 8.0)) * low;
	dusk *= mix(vec3(1.0), vec3(0.72,0.51,0.58) + amber * min(photo.r, 1.2), cloud);
	day = mix(day, dusk, twilight);
	vec3 solar = mix(vec3(1.0,0.91,0.77), amber, twilight);
	day += solar * (0.35*pow(facing,8.0) + 2.1*pow(facing,150.0)
		+ 19.0*smoothstep(0.99992,0.999987,facing));
	vec3 moon = normalize(vec3(-0.44,0.16,-0.87));
	float radius = length(v-moon);
	vec3 lunar = mix(vec3(0.003,0.006,0.021),vec3(0.042,0.071,0.14),low);
	lunar += vec3(0.27,0.52,0.85) * (0.46*exp(-16.0*radius)
		+ 3.2*(1.0-smoothstep(0.010,0.012,radius))) * (1.0-0.8*cloud);
	lunar += vec3(0.016,0.024,0.045)*min(photo.r,1.0);
	vec3 result = mix(day, lunar, dark);
	// A second, lower cloud deck drifts across the sun. Keep the environment
	// convolution stable while only the visible wisps move.
	if (detail > 0 || storm > 0.0) {
		float wind = AT_CUBEMAP_PASS ? 0.0 : riverside_wind;
		vec3 layer = textureLod(hemisphere, vec2(u+0.38+wind, latitude), 1.0).rgb;
		float thickness = smoothstep(0.12,0.95,layer.r);
		float opacity = mix(0.20*thickness, 1.0, storm);
		vec3 overcast = mix(vec3(0.61,0.70,0.82),vec3(0.14,0.18,0.24),storm);
		overcast *= 0.72 + 0.58*thickness + 0.34*min(photo.r,1.0);
		overcast *= mix(mix(vec3(1.0),amber*0.68,twilight),vec3(0.065,0.092,0.15),dark);
		result = mix(result,overcast,opacity);
	}
	vec3 ground = mix(vec3(0.135,0.145,0.16),vec3(0.015,0.021,0.04),dark);
	COLOR = mix(ground,result,smoothstep(-0.04,0.0,v.y));
}
