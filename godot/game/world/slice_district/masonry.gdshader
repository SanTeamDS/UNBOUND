shader_type spatial;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
#include "cloud_shadow.gdshaderinc"
#endif
uniform sampler2D roofs : filter_linear, repeat_disable;
uniform float water;
uniform float rain;

uniform sampler2D base_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D finish : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D variation : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color;
uniform float repeats;
uniform float strength;
uniform float rough;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// District boxes are axis aligned. Project once per face, matching
	// the world-space texture coordinates on adjacent batches.
	vec3 n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	vec3 t = abs(n.x) > 0.5 ? vec3(0.,0.,-1.) : vec3(1.,0.,0.);
	vec3 b = abs(n.y) > 0.5 ? vec3(0.,0.,1.) : vec3(0.,-1.,0.);
	UV = vec2(dot(world_pos,t), dot(world_pos,b));
	TANGENT = transpose(mat3(MODEL_MATRIX)) * t;
	BINORMAL = transpose(mat3(MODEL_MATRIX)) * b;
}

void fragment() {
	vec2 tile = UV * repeats;
	vec3 color = texture(base_color, tile).rgb;
	float micro = 1.0 - smoothstep(2.0, 10.0, length(VERTEX));
	vec2 r = texture(relief,tile).rg * 2.0 - 1.0;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	vec2 fine = texture(grain,UV * 1.73).rg * 2.0 - 1.0;
	vec2 slope = (r + fine * (micro * 0.38)) * strength;
#else
	vec2 slope = r * strength;
#endif
	NORMAL_MAP = normalize(vec3(slope,1.0)) * 0.5 + 0.5;
	// A low-frequency sample breaks up repeated spans. Keep the wash
	// near the ground uneven and leave the top of the facade clean.
	float patchiness = clamp(texture(variation, UV * 0.071 + vec2(0.31,0.18), 3.0).g - 0.14, -0.15, 0.18);
	float stain = 1.0 - smoothstep(0.12,0.95 + patchiness,world_pos.y);
	ALBEDO = color * tint.rgb * (1.0 + patchiness * 0.65) * mix(vec3(1.),vec3(0.77,0.75,0.71),stain);
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	ALBEDO *= cloud_light(world_pos);
#endif
	ROUGHNESS = clamp(texture(finish,tile).r * rough * (1.0 + patchiness * 0.24),0.0,1.0);
	if (water > 0.0 && length(VERTEX) < 28.0) {
		vec3 n = (INV_VIEW_MATRIX * vec4(NORMAL,0.0)).xyz;
		float roof = texture(roofs,(world_pos.xz + n.xz*0.17)/vec2(96.,64.)+0.5).r * 4.0;
		float exposed = smoothstep(roof-0.1,roof+0.06,world_pos.y) * (1.0-abs(n.y));
		float damp = exposed * (1.0-smoothstep(12.0,28.0,length(VERTEX))) * water;
		vec2 flow = vec2(UV.x*1.35, -world_pos.y*0.09);
		float trail = texture(variation,flow).g;
		float streak = sin(UV.x*38.0 + 1.2*sin(13.7*UV.x) + 1.4*trail);
		float rivulet = smoothstep(0.65,0.97,streak) * smoothstep(0.06,0.19,trail);
		float pulse = 0.5 + 0.5*sin(world_pos.y*3.1 + TIME*3.0 + trail*22.0);
		float film = damp * (0.29 + rivulet * (0.34 + 0.36*rain*pulse));
		ALBEDO *= 1.0 - 0.40*film;
		ROUGHNESS = mix(ROUGHNESS,0.22,film);
	}
}
