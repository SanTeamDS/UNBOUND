shader_type sky;

// Linear upper hemisphere. The photographed solar core is bounded so that
// the moving directional light can supply the only disk, including at dawn.
uniform sampler2D hemisphere : filter_linear_mipmap, repeat_enable;
uniform sampler2D ridges : filter_linear, repeat_enable;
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
	vec2 b = cloud_uv(v, (fract(phase + 0.5) - 0.5) * 2.4);
	vec2 a = vec2(0.0);
	vec3 photo = min(textureLod(hemisphere,b,0.0).rgb,vec3(1.55));
	// The static reflection pass has phase 0 and blend 1 for both cloud layers.
	if (!AT_CUBEMAP_PASS) {
		a = cloud_uv(v, (phase - 0.5) * 2.4);
		photo = mix(min(textureLod(hemisphere,a,0.0).rgb,vec3(1.55)), photo, blend);
	}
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
		float facing = clamp(dot(v, sun), 0.0, 1.0);
		day = photo * vec3(0.87, 0.96, 1.08);
		float halo = pow(facing, 8.0);
		// WorldPresentation already fades twilight by the lunar weight.
		// Keep the remaining daylight warm until mix(day, lunar, dark).
		float evening = dark > 0.0 ? 1.0 : twilight;
		float density = cloud * smoothstep(0.14, 0.83, photo.r);
		float rim = 4.0 * density * (1.0 - density);
		if (evening > 0.0) {
			// A broad rose band above a thin, sun-facing layer of gold.
			vec3 zenith = morning ? vec3(0.045,0.12,0.28) : vec3(0.026,0.066,0.18);
			vec3 rose = morning ? vec3(0.78,0.41,0.39) : vec3(0.70,0.215,0.215);
			float haze = exp(-5.3*h);
			vec3 dusk = mix(zenith, rose, haze * (0.72 + 0.28*facing));
			dusk += amber * low * (0.20 + 2.35*halo);
			vec3 shade = zenith + rose * (0.12 + 0.48*haze);
			shade += amber * min(photo.r, 1.2) * (0.16 + 0.75*halo);
			dusk = mix(dusk, shade, cloud * (0.9 - 0.48*low));
			day = mix(day, dusk, evening);
		}
		vec3 solar = mix(vec3(1.0,0.91,0.77), amber, evening);
		// Thin edges scatter sunlight while dense cores veil the disk.
		float transmission = 1.0 - 0.965*density;
		day += solar * (rim * (0.12*evening + 0.76*halo)
			+ 0.35*halo + transmission * (2.1*pow(facing,150.0)
			+ 19.0*smoothstep(0.99992,0.999987,facing)));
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
		float thickness = smoothstep(0.12,0.95,textureLod(hemisphere,b+offset,1.0).r);
		if (!AT_CUBEMAP_PASS) {
			thickness = mix(smoothstep(0.12,0.95,textureLod(hemisphere,a+offset,1.0).r), thickness, blend);
		}
		float opacity = mix(0.20*thickness, 1.0, storm);
		vec3 overcast = mix(vec3(0.61,0.70,0.82),vec3(0.14,0.18,0.24),storm);
		overcast *= 0.72 + 0.58*thickness + 0.34*min(photo.r,1.0);
		// The storm deck stays blue-grey overhead, with residual warmth below.
		vec3 rain_tint = mix(vec3(0.43,0.49,0.68), vec3(1.04,0.59,0.40), low);
		overcast *= mix(mix(vec3(1.0),rain_tint,twilight),vec3(0.065,0.092,0.15),dark);
		result = mix(result,overcast,opacity);
	}
	// Keep sky fill and wet reflections visible under full moon occlusion.
	if (AT_CUBEMAP_PASS) {
		result += vec3(0.055, 0.077, 0.115) * dark * (1.0 + 0.45 * storm);
	}
	vec3 ground = mix(vec3(0.135,0.145,0.16),vec3(0.015,0.021,0.04),dark);
	// The skyline is fixed in world space, including in IBL and mirrors.
	if (v.y < 0.13) {
		float azimuth = atan(v.z,v.x+1e-7) / TAU;
		vec2 profile = textureLod(ridges,vec2(azimuth,0.5),0.0).rg;
		float far_h = 0.009 + 0.11*profile.r;
		float near_h = -0.009 + 0.078*profile.g;
		float far_mask = 1.0-smoothstep(far_h-0.002,far_h+0.002,v.y);
		float near_mask = 1.0-smoothstep(near_h-0.0015,near_h+0.0015,v.y);
		vec3 rock = mix(vec3(0.13,0.19,0.265),vec3(0.136,0.074,0.13),twilight*(1.0-storm));
		rock *= 1.0-0.8*storm;
		rock = mix(rock,vec3(0.008,0.014,0.032),dark);
		vec3 mist = min(result,vec3(1.4,0.85,0.6));
		result = mix(result,mix(rock,mist,0.58+0.22*storm),far_mask);
		result = mix(result,mix(rock,mist,0.26+0.32*storm),near_mask);
	}
	COLOR = mix(ground,result,smoothstep(-0.07,-0.01,v.y));
}
