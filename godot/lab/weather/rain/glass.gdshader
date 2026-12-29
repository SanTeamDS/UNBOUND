shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://lab/weather/rain/windshield.gdshaderinc"

uniform float strength;
uniform float clock;
uniform float airflow;
varying vec2 local;
varying float opacity;

// Invert the motor's eased angle on both strokes. Only drops that arrived
// after the most recent pass survive, including when a frame skips the blade.
float since_pass(vec2 delta, vec2 axis) {
	float radius = length(delta);
	if (radius < INNER - 0.005 || radius > OUTER + 0.005 || delta.y <= 0.0) {
		return 10.0;
	}
	if (wipe.z <= 0.0 && abs(dot(delta, vec2(-axis.y, axis.x))) < 0.015 && dot(delta, axis) > 0.0) {
		return 0.0;
	}
	float position = (atan(delta.y, delta.x) - PARK) / ARC;
	if (position < 0.0 || position > 1.0) {
		return 10.0;
	}
	float crossing = acos(clamp(1.0 - 2.0 * position, -1.0, 1.0)) / TAU;
	float ago = min(fract(wipe.x - crossing), fract(wipe.x + crossing));
	return ago <= wipe.y ? ago * wipe.w + wipe.z : 10.0;
}

void vertex() {
	vec4 seed = INSTANCE_CUSTOM;
	float size = seed.z * seed.z;
	float run = smoothstep(0.36, 0.96, size);
	float duration = 0.45 + 0.67 * seed.x + 0.21 * run;
	float cycle = clock / duration + seed.w;
	float t = fract(cycle);
	vec2 p = fract(seed.xy + floor(cycle) * vec2(0.61803, 0.41421));
	p.y *= 0.61;
	p.x = (p.x * 2.0 - 1.0) * (0.694 - p.y * 0.20);
	float slide = max(0.0, t - 0.035);
	float travel = (0.008 + run * 0.29) * slide * slide;
	// Air pushes beads toward the pillars and slows their descent.
	p.x += airflow * p.x * travel * 0.62;
	travel *= 1.0 - 0.88 * airflow;
	p.y -= travel;
	p.x += run * 0.003 * sin(49.0 * travel + seed.w * TAU);
	vec2 axis = blade_axis();
	float last = 10.0;
	if (wipe.y > 0.0) {
		last = min(since_pass(p - pivot(0.0), axis), since_pass(p - pivot(1.0), axis));
	}
	float alive = smoothstep(-0.02, 0.015, last - t * duration);
	opacity = strength * alive * smoothstep(0.0, 0.06, p.y) * (1.0 - smoothstep(0.83, 1.0, t));
	float radius = (0.0021 + 0.0032 * size) * smoothstep(0.0, 0.04, t);
	float tail = min(travel * 0.75, 0.085 * run);
	vec2 extent = vec2(radius, radius * (1.65 + run * 0.65));
	vec2 offset = VERTEX.xy * 2.0 * extent;
	offset.y += (VERTEX.y + 0.5) * tail;
	local = offset / max(extent, vec2(0.00001));
	VERTEX = windshield(p + offset * step(0.001, opacity));
}

void fragment() {
	vec2 p = local;
	float d = dot(p,p);
	float body = 1.0 - smoothstep(0.67, 1.0, d);
	vec2 light = p - vec2(-0.29, 0.40);
	float shine = 1.0 - smoothstep(0.01, 0.18, dot(light,light));
	float rim = smoothstep(0.12, 0.82, d);
	float trail = (1.0 - smoothstep(0.06, 0.28, abs(p.x))) * smoothstep(0.45, 1.0, p.y);
	trail *= smoothstep(0.0, 0.35, UV.y) * (0.7 + 0.3 * sin(p.y * 2.7));
	float glint = max(shine, smoothstep(0.18, 0.72, -p.y));
	ALBEDO = mix(vec3(0.009, 0.018, 0.035), vec3(0.91, 0.97, 1.0), glint + 0.64 * trail);
	ALPHA = opacity * (body * (0.15 + 0.56 * rim + 0.85 * shine) + 0.60 * trail);
}
