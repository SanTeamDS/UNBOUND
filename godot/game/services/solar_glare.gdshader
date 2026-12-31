shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, fog_disabled, cull_disabled, shadows_disabled;

uniform sampler2D depth_map : hint_depth_texture, filter_nearest, repeat_disable;
#include "res://game/sky/cloud_plane.gdshaderinc"
global uniform float riverside_wind;
uniform sampler2D hemisphere : filter_linear_mipmap, repeat_enable;
uniform sampler2D ridges : filter_linear, repeat_enable;
uniform bool use_ridges = true;
uniform vec3 direction;
varying flat float transmission;
uniform vec3 eye;
uniform vec3 tint;
uniform bool shafts;
varying flat vec2 disk;

void vertex() {
	// Same wind, cloud opacity and horizon as the sky, once per vertex.
	float phase = riverside_wind;
	vec2 a = cloud_uv(direction, (phase-0.5)*2.4);
	vec2 b = cloud_uv(direction, (fract(phase+0.5)-0.5)*2.4);
	float blend = smoothstep(0.0,1.0,abs(2.0*phase-1.0));
	vec3 photo = mix(min(textureLod(hemisphere,a,0.0).rgb,vec3(1.55)),
		min(textureLod(hemisphere,b,0.0).rgb,vec3(1.55)),blend);
	float cloud = smoothstep(0.28,0.90,photo.r/max(photo.b,0.001));
	float azimuth = atan(direction.z,direction.x+1e-7)/TAU;
	float ridge = use_ridges ? 0.009 + 0.11*textureLod(ridges,vec2(azimuth,0.5),0.0).r : 0.0;
	transmission = (1.0-0.965*cloud*smoothstep(0.14,0.83,photo.r))
		* smoothstep(ridge-0.009,ridge+0.009,direction.y);
	vec4 clip = PROJECTION_MATRIX * VIEW_MATRIX * vec4(direction, 0.0);
	vec2 center = clip.xy / max(0.001, clip.w);
	disk = center * vec2(0.5,-0.5) + 0.5;
	vec2 aspect = vec2(VIEWPORT_SIZE.y / VIEWPORT_SIZE.x, 1.0);
	POSITION = vec4(center + VERTEX.xy * aspect * 1.24, 0.5, 1.0);
	// Exclude mirrors and probe captures.
	if (clip.w <= 0.0 || distance(INV_VIEW_MATRIX[3].xyz,eye) > 0.1) {
		POSITION = vec4(2.0,2.0,0.5,1.0);
	}
}

// Reverse Z. Only open sky can illuminate the lens.
float sky_at(vec2 uv) {
	return 1.0 - step(0.0000001, textureLod(depth_map,uv,0.0).r);
}

void fragment() {
	vec2 p = UV - 0.5;
	float r = length(p);
	vec2 delta = 0.005 * vec2(VIEWPORT_SIZE.y/VIEWPORT_SIZE.x,1.0);
	float open = 0.2 * (sky_at(disk) + sky_at(disk+delta) + sky_at(disk-delta)
		+ sky_at(disk+vec2(delta.x,-delta.y)) + sky_at(disk+vec2(-delta.x,delta.y)));
	float veil = exp(-7.5*r) * (1.0-smoothstep(0.33,0.5,r));
	float streak = exp(-abs(p.y)*165.0) * exp(-abs(p.x)*9.0);
	float edge = min(min(disk.x,disk.y),min(1.0-disk.x,1.0-disk.y));
	float rays = 0.0;
	if (shafts && edge > 0.0 && r < 0.49) {
		// Integrate visible sky towards the disk. Partial occlusion by
		// trees and roof edges breaks the veil into light shafts.
		vec2 step_uv = (SCREEN_UV-disk)/12.0;
		float jitter = fract(52.982 * fract(dot(FRAGCOORD.xy,vec2(0.06711,0.00584))));
		for (int i=0; i<12; i++) {
			rays += sky_at(disk + step_uv*(float(i)+jitter));
		}
		rays *= 1.0/12.0;
		rays *= (1.0-smoothstep(0.10,0.49,r)) * (0.45+0.55*open);
	}
	ALBEDO = tint * ((0.30*veil + 0.15*streak)*open + 0.15*rays);
	ALPHA = transmission * smoothstep(0.0,0.07,edge);
}
