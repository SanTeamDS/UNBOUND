shader_type spatial;
#include "finish.gdshaderinc"
uniform vec4 finish : source_color;
uniform float metal;
uniform float rough;
uniform float reflectance;
uniform bool cabin;
uniform bool leather;
uniform bool coated;
varying vec3 part;
void vertex() {
	part = VERTEX;
	TANGENT = panel_tangent(NORMAL);
	BINORMAL = cross(NORMAL,TANGENT);
}
void fragment() {
	float px = length(fwidth(part));
	float water = cabin ? 0.0 : wetness;
	float dust = cabin ? 0.0 : dirt * (coated ? 0.44 : 0.28);
	float grain = 0.0;
	if (surface_detail > 0) {
		if (metal <= 0.5) {
			float freq = leather ? 112.0 : 185.0;
			grain = fleck(part*freq, px*freq);
		} else if (px < 0.0023) {
			grain = sin(dot(part,vec3(1270.0,173.0,319.0))) * 0.24 *
				(1.0-smoothstep(0.0007,0.0023,px));
		}
		if (surface_detail == 2) {
			if (px < 0.0012) grain += scuffs(part,px) * (metal > 0.5 ? 0.86 : 0.2);
			if (dust > 0.0 && px < 0.016) dust *= 1.0 + dust_variation(part,px);
		}
	}
	ALBEDO = mix(finish.rgb * (1.0+grain*(leather ? 0.42 : 0.14)),vec3(0.13,0.087,0.056),dust);
	// Use panel space for relief and the panel tangent frame for reflections.
	float dry = (1.0-water)*(1.0-dust);
	ANISOTROPY_FLOW = vec2(1.0,0.0);
	ANISOTROPY = surface_detail > 0 && metal > 0.5 ? 0.35*dry : 0.0;
	if (surface_detail > 0 && (metal > 0.5 || leather)) {
		vec3 slope = metal > 0.5 ? vec3(0.0,0.085,0.016) : vec3(0.05,0.027,0.032);
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX*MODEL_MATRIX)*slope*(grain*dry));
	}
	ALBEDO *= 1.0-0.18*water;
	METALLIC = metal*(1.0-dust);
	SPECULAR = mix(reflectance,0.57,water);
	ROUGHNESS = clamp(mix(mix(rough,0.83,dust)+grain*0.19,0.17,water*0.8),0.09,1.0);
	// Wheel axis is local X. Recesses inside the barrel receive less sky light.
	if (coated) {
		float face = smoothstep(0.025, 0.105, abs(part.x));
		AO = mix(0.36, 1.0, face);
		ROUGHNESS += 0.09*(1.0-face);
	}
	// Filter specular highlights across curved silhouettes and rim spokes.
	vec3 spread = fwidth(NORMAL);
	float variance = min(0.045,0.18*dot(spread,spread));
	ROUGHNESS = sqrt(min(1.0,ROUGHNESS*ROUGHNESS+variance));
	CLEARCOAT = (coated ? 0.48 : 0.0)*(1.0-dust) + 0.32*water;
	CLEARCOAT_ROUGHNESS = 0.17 - 0.08*water;
}
