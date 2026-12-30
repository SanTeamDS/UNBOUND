shader_type spatial;
#include "street_map.gdshaderinc"
uniform bool street_lit;

#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
#include "cloud_shadow.gdshaderinc"
#include "road_film.gdshaderinc"
#define ROAD_FILTER filter_linear_mipmap_anisotropic
#else
#define ROAD_FILTER filter_linear_mipmap
#endif

uniform sampler2D aggregate : source_color, ROAD_FILTER, repeat_enable;
uniform sampler2D relief : hint_normal, ROAD_FILTER, repeat_enable;
uniform sampler2D finish : ROAD_FILTER, repeat_enable;
uniform sampler2D wear : filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color;
uniform float strength;
uniform float rough;
uniform float wetness;
uniform int detail;

void vertex() {
	// All strips share one projection, even where their top faces overlap.
	UV = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	TANGENT = vec3(1.,0.,0.);
	BINORMAL = vec3(0.,0.,1.);
}

void fragment() {
	// One linear atlas, no separate decal geometry or transparent passes.
	vec2 wear_uv = (UV + vec2(45.,25.)) / vec2(90.,45.);
	vec4 mask = texture(wear, wear_uv);
	float repair = mask.g;
	float dust = max(mask.b - 0.5, 0.0);
	float oil = max(0.5 - mask.b, 0.0);
	float split = mask.a;
	float age = mask.r - 0.5;

	// Bend the photographed tire arcs with the smooth part of the unique
	// macro field. Both color and normal use exactly the same coordinates.
	float warp = textureLod(wear, wear_uv, 4.0).r - 0.5;
	vec2 a = UV * 0.29 + warp * vec2(0.21, -0.13);
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	// Rotate the second sample and undo its rotation on the sampled normals.
	mat2 rotation = mat2(vec2(0.8,0.6), vec2(-0.6,0.8));
	vec2 b = rotation * UV * 0.473 + vec2(0.16,0.72) + warp * vec2(0.16, 0.21);
	float blend = mix(smoothstep(-0.28, 0.24, age), 0.94, repair);
	vec3 stone = mix(texture(aggregate,a).rgb, texture(aggregate,b).rgb, blend);
#else
	// A single grain layer on Mobile. The unique warp still breaks tiling.
	vec3 stone = texture(aggregate,a).rgb;
#endif
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	float grit = texture(finish,a).r;
#else
	// At night the wear map already describes polished tracks and repairs.
	// Retain the full roughness scan for wet reflections and daylight.
	float grit = 0.88;
	if (!street_lit || wetness > 0.0) { grit = texture(finish,a).r; }
#endif
	float film = 0.0;
	float porosity = 0.0;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	if (wetness > 0.0) {
		film = road_film(UV);
		porosity = smoothstep(-0.15, 0.23, age + 0.46*warp + dust - 0.24*repair - oil);
		// Exposed grain breaks up the fringe, never the deep water.
		film += film * (1.0-film) * (0.90 - 1.80*porosity);
	}
#endif
	if (detail > 0) {
		vec2 n = texture(relief,a).rg * 2.0 - 1.0;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
		vec2 m = (texture(relief,b).rg * 2.0 - 1.0) * rotation;
		vec2 slope = mix(n,m,blend);
#else
		vec2 slope = n;
#endif
		float fine = 1.0 - smoothstep(4.0, 15.0, length(VERTEX));
		// Sub-texel branches converge to filtered coverage at distance.
		float core = smoothstep(0.18, 0.58, split + slope.x * 0.085);
		split = mix(split, 0.27 * split + 0.56 * core, fine);
		float seal = 4.0 * repair * (1.0 - repair);
		oil += 0.20 * seal * fine;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
		if (detail == 2) {
			float close_range = 1.0 - smoothstep(2.0, 10.0, length(VERTEX));
			slope += (texture(relief, UV * 1.73).rg * 2.0 - 1.0) * close_range * 0.36;
			grit = mix(grit, texture(finish,b).r, blend);
		}
#endif
		float relief_scale = mix(1.0 + wetness * porosity * 0.58, 0.045, film);
		NORMAL_MAP = normalize(vec3(slope * strength * relief_scale, 1.0)) * 0.5 + 0.5;
	}
	vec3 road = stone * tint.rgb * vec3(0.97,1.0,0.93);
	road *= 1.0 + age * 0.62;
	road *= 1.0 - repair * 0.39;
	road *= 1.0 - min(0.62, oil * 1.26);
	road = mix(road, vec3(0.20,0.157,0.108) * (1.0-wetness*0.52), dust * 0.91);
	road *= 1.0 - 0.88 * split;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	if (detail == 2) { road *= cloud_light(vec3(UV.x,0.0,UV.y)); }
	road *= mix(1.0, mix(0.65, 1.14, porosity), wetness) * (1.0 - 0.31*film);
#endif
	ALBEDO = road;
	if (street_lit) {
		EMISSION = road * street_light(UV) * (1.1 + wetness * 0.6);
	}
	ROUGHNESS = clamp(rough * (grit + 0.09*age - 0.16*repair - 0.68*oil + 0.32*dust + 0.2*split), 0.12, 1.0);
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	// Keep the water highlight in the opaque pass so SSR can resolve it.
	float pavement = clamp(ROUGHNESS + wetness * (0.25*porosity - 0.085), 0.12, 1.0);
	ROUGHNESS = mix(pavement, 0.064, film);
	SPECULAR = mix(0.50, 0.36, film);
#endif
}
