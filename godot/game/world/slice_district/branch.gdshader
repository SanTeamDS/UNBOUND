shader_type spatial;
render_mode world_vertex_coords;
#include "sway.gdshaderinc"
uniform vec4 bark : source_color;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
varying float height;

void vertex() {
	height = VERTEX.y;
	// Follow the cylinder's own axis so the grain moves with the wood.
	UV.y *= length(MODEL_MATRIX[1].xyz) * 0.28;
	UV += MODEL_MATRIX[3].xz * 0.31;
	VERTEX = bend(VERTEX, 0.0);
}

void fragment() {
	float fiber = texture(grain,UV).r;
	float ridge = texture(grain,UV+vec2(1.0/256.0,0.0)).r;
	float fissure = 1.0-smoothstep(0.20,0.49,fiber);
	float root = 1.0-smoothstep(0.12,0.78,height);
	ALBEDO = bark.rgb * (0.65+0.65*fiber-0.42*fissure) * (1.0-0.35*root);
	AO = 1.0-0.31*root-0.14*fissure;
	NORMAL_MAP = vec3(clamp(0.5+(fiber-ridge)*1.6,0.16,0.84),0.5,1.0);
	ROUGHNESS = 0.86+0.11*fissure;
}
