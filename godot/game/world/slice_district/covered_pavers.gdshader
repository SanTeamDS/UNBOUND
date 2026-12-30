shader_type spatial;
uniform sampler2D roofs : filter_linear, repeat_disable;
uniform sampler2D stone : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D finish : filter_linear_mipmap, repeat_enable;
uniform float water;
uniform bool plaza;
uniform bool track;
uniform vec3 tint : source_color;
uniform sampler2D contacts : filter_linear_mipmap, repeat_disable, hint_default_black;
uniform bool relief_enabled;
void vertex() {
	UV = (MODEL_MATRIX * vec4(VERTEX,1.0)).xz;
	TANGENT = vec3(1.,0.,0.);
	BINORMAL = vec3(0.,0.,1.);
}
void fragment() {
	vec2 uv = UV * (track ? 0.58 : (plaza ? 0.52 : 0.50));
	vec3 tile = texture(stone,uv).rgb;
	float roof = water > 0.0 ? texture(roofs,UV/vec2(96.,64.)+0.5).r : 0.0;
	float wet = water * (1.0-smoothstep(0.04,0.72,roof));
	ALBEDO = tile * mix(plaza ? vec3(0.62,0.60,0.49) : vec3(0.54,0.50,0.40),vec3(0.34,0.36,0.39),wet);
	if (plaza) {
		if (track) ALBEDO = tile * tint * (1.0-0.28*wet);
	}
	vec2 span = plaza ? vec2(40.0) : vec2(96.0,64.0);
	float contact = texture(contacts,UV/span+0.5).r;
	ALBEDO *= 1.0-0.62*contact;
	AO = 1.0-0.68*contact;
	float grain = texture(finish,uv).r;
	float soak = wet * mix(1.0,0.63,smoothstep(0.62,0.94,grain));
	ROUGHNESS = grain * mix(0.92,0.34,soak);
	if (relief_enabled) {
		NORMAL_MAP = texture(relief,uv).rgb;
		NORMAL_MAP_DEPTH = mix(0.65,0.43,soak);
	}
}
