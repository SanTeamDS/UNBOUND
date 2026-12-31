shader_type spatial;
#include "finish.gdshaderinc"
uniform float radius = 0.4317;
varying vec3 wheel;
void vertex() { wheel = VERTEX; }
void fragment() {
	// Sidewall moulding stays concentric on both sides of the axle.
	float r = length(wheel.yz)*0.4317/radius;
	float pixel = max(fwidth(r),0.0001);
	float bead = min(abs(r-0.372),abs(r-0.402));
	float ring = (1.0-smoothstep(0.001,0.002+pixel,bead))*min(1.0,0.003/pixel);
	float tread = smoothstep(0.414,0.431,r);
	ALBEDO = vec3(0.012,0.013,0.015)*(0.86+0.65*ring+0.26*tread);
	float groove = abs(fract(wheel.x*17.0+0.5)-0.5);
	float channel = (1.0-smoothstep(0.035,0.095,groove))*tread*(1.0-smoothstep(0.006,0.024,fwidth(wheel.x)));
	ALBEDO *= 1.0-0.6*channel;
	SPECULAR = 0.29;
	ROUGHNESS = 0.59+0.19*tread-0.13*ring;
	float footprint = length(fwidth(wheel));
	if (surface_detail > 0) {
		// At these cutoffs the filtered contribution is exactly zero.
		// Keep all derivatives above the non-uniform branches.
		if (tread > 0.0 && footprint < 0.006) {
			float theta = atan(wheel.y,wheel.z);
			float block = abs(sin(36.0*theta + 29.0*abs(wheel.x)));
			float cut = tread * (1.0-smoothstep(0.05,0.28,block)) *
				(1.0-smoothstep(0.001,0.006,footprint));
			ALBEDO *= 1.0 - 0.47 * cut;
		}
		if (surface_detail == 2 && footprint*160.0 < 0.48) {
			ROUGHNESS += 0.19 * fleck(wheel*160.0, footprint*160.0);
		}
	}
	float dust = dirt * (0.38 + 0.26*tread) * (1.0-0.7*channel);
	ALBEDO = mix(ALBEDO, vec3(0.108,0.075,0.047), dust) * (1.0-0.42*wetness);
	ROUGHNESS = mix(ROUGHNESS, 0.29+0.12*tread, wetness);
	SPECULAR += 0.17*wetness;
}
