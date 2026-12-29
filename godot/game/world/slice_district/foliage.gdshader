shader_type spatial;
render_mode world_vertex_coords, cull_disabled, specular_disabled;
#include "sway.gdshaderinc"
uniform sampler2D spray : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 crop;
uniform bool flutter;

void vertex() {
	UV = UV * crop.xy + crop.zw;
	float tip = flutter ? (1.0 - UV.y) : 0.0;
	VERTEX = bend(VERTEX, tip);
}

void fragment() {
	vec4 leaf = texture(spray, UV);
	ALPHA = leaf.a;
	ALPHA_SCISSOR_THRESHOLD = 0.43;
	ALBEDO = leaf.rgb;
	ROUGHNESS = 0.88;
	// Thin leaves transmit green light from the opposite hemisphere.
	// Retain color variation from the spray instead of a uniform glow.
	BACKLIGHT = vec3(0.048,0.065,0.019) + leaf.rgb * vec3(0.42,0.46,0.18);
}
