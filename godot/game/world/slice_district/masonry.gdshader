shader_type spatial;
#include "cloud_shadow.gdshaderinc"

uniform sampler2D base_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D finish : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D variation : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color;
uniform float repeats;
uniform float strength;
uniform float rough;
uniform bool road;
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
	vec2 fine = texture(grain,UV * 1.73).rg * 2.0 - 1.0;
	vec2 slope = (r + fine * (micro * 0.38)) * strength;
	NORMAL_MAP = normalize(vec3(slope,1.0)) * 0.5 + 0.5;
	// A low-frequency sample breaks up repeated spans. Keep the wash
	// near the ground uneven and leave the top of the facade clean.
	float patchiness = clamp(texture(variation, UV * 0.071 + vec2(0.31,0.18), 3.0).g - 0.14, -0.15, 0.18);
	float stain = road ? 0.0 : 1.0 - smoothstep(0.12,0.95 + patchiness,world_pos.y);
	ALBEDO = color * tint.rgb * (1.0 + patchiness * 0.65) * mix(vec3(1.),vec3(0.77,0.75,0.71),stain);
	ALBEDO *= cloud_light(world_pos);
	ROUGHNESS = clamp(texture(finish,tile).r * rough * (1.0 + patchiness * 0.24),0.0,1.0);
}
