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
void vertex() { part = VERTEX; }
void fragment() {
	float px = length(fwidth(part));
	float water = cabin ? 0.0 : wetness;
	float dust = cabin ? 0.0 : dirt * (coated ? 0.44 : 0.28);
	float grain = 0.0;
	if (surface_detail > 0) {
		float freq = leather ? 112.0 : 185.0;
		grain = fleck(part*freq, px*freq);
		if (metal > 0.5) {
			grain = sin(dot(part,vec3(1270.0,173.0,319.0))) * 0.24 *
				(1.0-smoothstep(0.0007,0.0023,px));
		}
		if (surface_detail == 2) {
			grain += scuffs(part,px) * (metal > 0.5 ? 0.86 : 0.2);
			dust *= 1.0 + fleck(part*31.0,px*31.0);
		}
	}
	ALBEDO = mix(finish.rgb * (1.0+grain*(leather ? 0.42 : 0.14)),vec3(0.13,0.087,0.056),dust);
	ALBEDO *= 1.0-0.18*water;
	METALLIC = metal*(1.0-dust);
	SPECULAR = mix(reflectance,0.57,water);
	ROUGHNESS = clamp(mix(mix(rough,0.83,dust)+grain*0.19,0.17,water*0.8),0.09,1.0);
	CLEARCOAT = (coated ? 0.48 : 0.0)*(1.0-dust) + 0.32*water;
	CLEARCOAT_ROUGHNESS = 0.17 - 0.08*water;
}
