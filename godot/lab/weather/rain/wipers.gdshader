shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
#include "res://lab/weather/rain/windshield.gdshaderinc"

uniform bool night;
varying flat float arm;

void vertex() {
	arm = INSTANCE_CUSTOM.y;
	float u = UV.x;
	vec2 axis = blade_axis();
	vec2 side = vec2(-axis.y, axis.x);
	vec2 base = pivot(INSTANCE_CUSTOM.x);
	float joint = 1.0 - smoothstep(0.05, 0.078, abs(u - 0.5));
	float span = 1.0 - 2.0 * UV.y;
	float bevel = 1.0 - abs(span);
	// Contact lip, raised spoiler and the wider central clamp.
	float width = (0.0095 + 0.008 * joint) * (1.0 - 0.32 * pow(abs(2.0*u - 1.0), 6.0));
	vec2 p = base + axis * mix(INNER, OUTER, u) + side * (span * width);
	float height = 0.002 + (0.020 + 0.014 * joint) * min(1.0, 1.45 * bevel);
	if (arm > 0.5) {
		// The arm is fixed at the cowl, with a dogleg leading to the clamp.
		p = base + mix(vec2(0.016, -0.065), axis * 0.347, u);
		p += side * (span * mix(0.014, 0.008, u) - 0.035 * sin(PI*u));
		height = 0.016 + 0.009 * u + 0.011 * min(1.0, 2.5 * bevel);
	}
	VERTEX = windshield(p) + vec3(0.0, 0.86, -0.51) * height;
}

void fragment() {
	float hinge = 1.0 - smoothstep(0.050, 0.057, abs(UV.x - 0.50));
	float ridge = 1.0 - smoothstep(0.025, 0.10, abs(UV.y - 0.20));
	float seam = smoothstep(0.044, 0.047, abs(UV.x - 0.50)) * hinge;
	float trim = mix(0.003 + 0.021 * hinge + 0.055 * seam, 0.014, arm);
	trim += 0.075 * ridge + 0.009 * (1.0 - UV.y);
	ALBEDO = vec3(0.76, 0.86, 1.0) * trim * (night ? 0.45 : 1.0);
}
