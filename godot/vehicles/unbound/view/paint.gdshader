shader_type spatial;
uniform bool detailed = false;
uniform float coat = 0.8;
uniform bool hatch = false;
uniform bool offroad = false;
#include "finish.gdshaderinc"
uniform bool beads = false;
varying vec3 local;
void vertex() { local = VERTEX; }
void fragment() {
	float x = abs(local.x);
	float aa = max(0.55*fwidth(x), 0.0005);
	float stripes = smoothstep(0.02581-aa,0.02581+aa,x)*(1.0-smoothstep(0.14863-aa,0.14863+aa,x));
	float cutoff = local.z < -2.0 ? 0.16 : (local.z > 1.4 ? 0.95408 : 0.80);
	float mask = stripes*step(cutoff,local.y);
	// Pearlescent basecoat shifts towards amber on grazing surfaces.
	float edge = 1.0-clamp(dot(NORMAL,VIEW),0.0,1.0);
	vec3 enamel = mix(vec3(0.94,0.194,0.005),vec3(1.0,0.375,0.014),edge*edge);
	if (hatch) {
		enamel = mix(vec3(0.014,0.135,0.44),vec3(0.025,0.39,0.66),edge*edge);
		mask = 0.0;
	}
	if (offroad) {
		enamel = mix(vec3(0.125,0.205,0.145),vec3(0.31,0.39,0.25),edge*edge);
		mask = 0.0;
	}
	ALBEDO = mix(enamel,vec3(0.008,0.012,0.019),mask);
	METALLIC = mix(offroad ? 0.24 : 0.46,0.13,mask);
	SPECULAR = 0.52;
	float variance = min(0.055,dot(fwidth(NORMAL),fwidth(NORMAL))*0.24);
	ROUGHNESS = sqrt(0.042+variance+0.026*mask);
	CLEARCOAT = coat;
	CLEARCOAT_ROUGHNESS = sqrt(0.009+variance);
	// Water film remains even with the expensive clearcoat pass disabled.
	float footprint = length(fwidth(local));
	if (surface_detail > 0 && coat > 0.0) {
		// Subtle orange peel in panel space, filtered by projected pixel size.
		float close = 1.0-smoothstep(0.004,0.026,footprint);
		vec3 ripple = sin(local.yzx*223.0 + sin(local.zxy*132.0))*cos(local.zxy*175.0);
		NORMAL = normalize(NORMAL+mat3(VIEW_MATRIX*MODEL_MATRIX)*ripple*(0.012*close*(1.0-wetness)));
		CLEARCOAT_ROUGHNESS = sqrt((detailed ? 0.005 : 0.008)+variance+0.006*mask);
		if (surface_detail == 2 && footprint < 0.003) {
			float grain = fleck(local * 225.0, footprint * 225.0) * (1.0-mask);
			ALBEDO *= 1.0 + 0.38 * grain;
			METALLIC += 0.28 * grain;
			ROUGHNESS -= 0.13 * grain;
			CLEARCOAT_ROUGHNESS += 0.16 * scuffs(local, footprint) * (1.0-wetness);
		}
	}
	if (wetness > 0.0) {
		ALBEDO *= 1.0 - 0.11 * wetness;
		ROUGHNESS = mix(ROUGHNESS, sqrt(0.012+variance), wetness);
		SPECULAR += 0.14 * wetness;
		// Object-space droplets stay attached to the panels and fade before aliasing.
		float detail = 1.0 - smoothstep(0.003, 0.013, footprint);
		if (surface_detail > 0 && beads && detail > 0.0) {
			vec3 p = local * 52.0;
			vec3 h = fract(floor(p) * vec3(0.1031,0.11369,0.13787));
			h += dot(h,h.yzx + 19.19);
			h = fract((h.xxy + h.yxx) * h.zyx);
			vec3 delta = fract(p) - 0.5 - (h - 0.5) * 0.46;
			float drop = 1.0 - smoothstep(0.08,0.26,length(delta));
			vec3 bend = mat3(VIEW_MATRIX * MODEL_MATRIX) * delta;
			NORMAL = normalize(NORMAL + bend * (4.0 * drop * detail * wetness));
		}
	}
	if (dirt > 0.0) {
		float skirt = 1.0 - smoothstep(0.15, offroad ? 1.55 : 0.96, local.y);
		float mud = dirt * (0.055 + 0.67 * skirt);
		if (surface_detail > 0) {
			float streak = sin(local.z*33.0 + local.y*12.0 + sin(local.x*21.0));
			mud *= 1.0 + 0.17 * streak * (1.0-smoothstep(0.018,0.08,footprint));
			mud *= 1.0 + fleck(local * 39.0, footprint * 39.0);
		}
		mud = min(mud, 0.92);
		ALBEDO = mix(ALBEDO, vec3(0.16,0.112,0.068)*(1.0-0.54*wetness), mud);
		ROUGHNESS = mix(ROUGHNESS, 0.86-0.42*wetness, mud);
		METALLIC *= 1.0-mud;
		CLEARCOAT *= 1.0-mud;
	}
}
