#include "res://game/sky/cloud_plane.gdshaderinc"
global uniform float riverside_wind;
global uniform vec4 riverside_sun;
uniform sampler2D cloud_map : filter_linear_mipmap, repeat_enable;

// Trace toward the sun to intersect the same translating HDR layer.
// The coarse mip softens the penumbra; no extra lights or shadow maps.
float cloud_light(vec3 p) {
	if (riverside_sun.w <= 0.0) { return 1.0; }
	vec3 sun = riverside_sun.xyz;
	vec3 ray = sun * (1.0 - p.y / 115.0);
	ray.xz += p.xz * (sun.y / 115.0);
	ray.y = sun.y;
	float phase = riverside_wind;
	vec2 a = cloud_uv(ray, (phase - 0.5) * 2.4);
	vec2 b = cloud_uv(ray, (fract(phase + 0.5) - 0.5) * 2.4);
	float blend = smoothstep(0.0, 1.0, abs(2.0 * phase - 1.0));
	vec3 photo = mix(min(textureLod(cloud_map,a,4.0).rgb,vec3(1.55)),
		min(textureLod(cloud_map,b,4.0).rgb,vec3(1.55)), blend);
	float cover = smoothstep(0.39, 0.85, photo.r / max(photo.b,0.001));
	return 1.0 - cover * riverside_sun.w;
}
