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

#include "cloud_plane.gdshaderinc"

void sky() {
	vec3 v = EYEDIR;
	float h = max(0.0, v.y);
	float dark = moon_weight < 0.0 ? float(night) : moon_weight;
	float storm = cloud_cover;
	// Reset each phase only while invisible. Keep IBL stable and the
	// physical sun and moon independent of cloud motion.
	float phase = AT_CUBEMAP_PASS ? 0.0 : riverside_wind;
	float blend = smoothstep(0.0, 1.0, abs(2.0 * phase - 1.0));
	vec2 a = cloud_uv(v, (phase - 0.5) * 2.4);
	vec2 b = cloud_uv(v, (fract(phase + 0.5) - 0.5) * 2.4);
	vec3 photo = mix(min(textureLod(hemisphere,a,0.0).rgb,vec3(1.55)),
		min(textureLod(hemisphere,b,0.0).rgb,vec3(1.55)), blend);
	float cloud = smoothstep(0.28, 0.90, photo.r / max(photo.b, 0.001));
	float low = exp(-7.0*h);
	vec3 amber = morning ? vec3(1.0,0.52,0.24) : vec3(1.0,0.28,0.065);
	// These branches are uniform across the entire sky draw. A solid
	// storm replaces both disks, while twilight can still mix them.
	vec3 day = vec3(0.0);
	vec3 lunar = vec3(0.0);
	if (storm < 1.0 && dark < 1.0) {
		vec3 sun = LIGHT0_DIRECTION;
		if (dark > 0.0) {
			sun = normalize(vec3(morning ? -0.326 : 0.326, 0.087 - 0.48 * dark, -0.946));
		}
		float facing = max(dot(v, sun), 0.0);
		day = photo * vec3(0.87, 0.96, 1.08);
		float halo = pow(facing, 8.0);
		if (twilight > 0.0) {
			vec3 dusk = mix(vec3(0.045,0.073,0.19), vec3(0.73,0.24,0.14), low);
			dusk += amber * (0.25 + 2.4 * halo) * low;
			dusk *= mix(vec3(1.0), vec3(0.72,0.51,0.58) + amber * min(photo.r, 1.2), cloud);
			day = mix(day, dusk, twilight);
		}
		vec3 solar = mix(vec3(1.0,0.91,0.77), amber, twilight);
		day += solar * (0.35*halo + 2.1*pow(facing,150.0)
			+ 19.0*smoothstep(0.99992,0.999987,facing));
	}
	if (storm < 1.0 && dark > 0.0) {
		vec3 moon = normalize(vec3(-0.44,0.16,-0.87));
		float radius = length(v-moon);
		lunar = mix(vec3(0.003,0.006,0.021),vec3(0.042,0.071,0.14),low);
		lunar += vec3(0.27,0.52,0.85) * (0.46*exp(-16.0*radius)
			+ 3.2*(1.0-smoothstep(0.010,0.012,radius))) * (1.0-0.8*cloud);
		lunar += vec3(0.016,0.024,0.045)*min(photo.r,1.0);
	}
	vec3 result = mix(day, lunar, dark);
	// Offset the source, not the wind direction.
	if (detail > 0 || storm > 0.0) {
		vec2 offset = vec2(0.38,0.0);
		float thickness = mix(smoothstep(0.12,0.95,textureLod(hemisphere,a+offset,1.0).r),
			smoothstep(0.12,0.95,textureLod(hemisphere,b+offset,1.0).r), blend);
		float opacity = mix(0.20*thickness, 1.0, storm);
		vec3 overcast = mix(vec3(0.61,0.70,0.82),vec3(0.14,0.18,0.24),storm);
		overcast *= 0.72 + 0.58*thickness + 0.34*min(photo.r,1.0);
		overcast *= mix(mix(vec3(1.0),amber*0.68,twilight),vec3(0.065,0.092,0.15),dark);
		result = mix(result,overcast,opacity);
	}
	// Keep sky fill and wet reflections visible under full moon occlusion.
	if (AT_CUBEMAP_PASS) {
		result += vec3(0.055, 0.077, 0.115) * dark * (1.0 + 0.45 * storm);
	}
	vec3 ground = mix(vec3(0.135,0.145,0.16),vec3(0.015,0.021,0.04),dark);
	COLOR = mix(ground,result,smoothstep(-0.04,0.0,v.y));
}
