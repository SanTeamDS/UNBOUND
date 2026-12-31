shader_type spatial;
render_mode cull_disabled, depth_draw_never, ambient_light_disabled, specular_disabled;
#include "fall_common.gdshaderinc"
uniform float night_weight;

void fragment() {
	vec2 edge = 1.0 - abs(UV * 2.0 - 1.0);
	ALPHA = COLOR.a * edge.x * edge.y;
	ALBEDO = vec3(0.94, 0.97, 1.0);
	// Retain a cool skylight floor where buildings block direct light.
	EMISSION = vec3(0.68, 0.81, 0.96) * mix(0.72, 0.34, night_weight);
}

void light() {
	// A streak scatters from either side. Use the actual spot cone, shadow
	// atlas and lamp colour, with a soft limit near the lens.
	float phase = 0.35 + 0.65 * pow(max(dot(-LIGHT, VIEW), 0.0), 4.0);
	vec3 flux = LIGHT_COLOR * ATTENUATION * phase;
	float gain = LIGHT_IS_DIRECTIONAL ? 0.12 : 0.68;
	DIFFUSE_LIGHT += 5.0 * flux * gain / (5.0 + flux * gain);
}
