shader_type spatial;
#include "street_map.gdshaderinc"
uniform bool street_lit;
#include "cloud_shadow.gdshaderinc"
#include "road_film.gdshaderinc"

uniform sampler2D wear : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D grit : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float wetness;
uniform bool detailed;
varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	// Use a single world-space wear pattern across all paint strips.
	// Filter the chipped edges back to continuous markings at distance.
	float near_weight = 1.0 - smoothstep(7.0, 27.0, length(VERTEX));
	float coverage = 1.0;
	float film = road_film(world_xz);
	if (detailed) {
		vec2 edge = min(UV, 1.0 - UV);
		float rim = 1.0 - smoothstep(0.0, 0.075, min(edge.x,edge.y));
		vec2 rotated = mat2(vec2(0.8,0.6),vec2(-0.6,0.8)) * world_xz;
		float coarse = texture(wear, rotated * 0.31).g;
		float speck = texture(wear, world_xz.yx * 1.23 + rotated * 0.47).r;
		float loss = smoothstep(0.17, 0.32, coarse * 0.55 + speck * 0.45 + rim * 0.068);
		coverage = 1.0 - near_weight * loss;
		vec2 slope = texture(grit, world_xz * 0.29).rg * 2.0 - 1.0;
		NORMAL_MAP = normalize(vec3(slope * mix(0.36,0.015,film), 1.0)) * 0.5 + 0.5;
	}
	ALPHA = coverage;
	ALPHA_SCISSOR_THRESHOLD = 0.40;
	ALBEDO = COLOR.rgb * mix(0.92,0.64,wetness) * mix(0.36,1.0,coverage) * (1.0-0.28*film);
	if (detailed) { ALBEDO *= cloud_light(vec3(world_xz.x,0.0,world_xz.y)); }
	if (street_lit) { EMISSION = ALBEDO * street_light(world_xz); }
	ROUGHNESS = mix(mix(0.84,0.36,wetness),0.064,film);
	SPECULAR = mix(0.5,0.36,film);
}
