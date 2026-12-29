shader_type spatial;
render_mode world_vertex_coords;
#include "sway.gdshaderinc"
uniform vec4 bark : source_color;

void vertex() {
	VERTEX = bend(VERTEX, 0.0);
}

void fragment() {
	ALBEDO = bark.rgb;
	ROUGHNESS = 0.9;
}
