shader_type spatial;
render_mode unshaded, cull_back;
#include "finish.gdshaderinc"
uniform bool leather;
varying vec3 part;
void vertex() { part = VERTEX; }

// A broad windscreen and two side windows form the cabin's soft reflections.
// View space keeps the sheen stable as the steering wheel rotates.
uniform vec4 finish : source_color;
uniform float metal;
uniform float rough;
void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 r = reflect(-VIEW, n);
	float top = max(0.0, dot(n, normalize(vec3(0.18, 1.0, 0.18))));
	float side = abs(n.x);
	float falloff = smoothstep(-0.45, 0.05, VERTEX.y);
	float sky = smoothstep(0.42, 0.98, r.y) * (1.0 - 0.8 * abs(r.x));
	float window = smoothstep(0.78, 1.0, abs(r.x)) * smoothstep(-0.5, 0.38, r.y);
	float sheen = pow(max(0.0, sky + 0.32 * window), 1.0 + 2.0 * (1.0 - rough));
	float edge = pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 4.0);
	vec3 base = finish.rgb * (1.0 - 0.91 * metal) * (0.26 + 0.84 * top + 0.14 * side) * (0.55 + 0.45 * falloff);
	vec3 spec = vec3(0.85, 0.94, 1.0) * (sheen + 0.19 * edge) * (0.24 + 0.28 * metal) * (1.0 - rough);
	ALBEDO = base + spec * (0.25 + 0.75 * smoothstep(0.007, 0.028, finish.g));
	float px = length(fwidth(part));
	if (surface_detail > 0) {
		float freq = leather ? 112.0 : 190.0;
		ALBEDO *= 1.0 + fleck(part*freq,px*freq) * (leather ? 0.43 : 0.19);
		if (surface_detail == 2) {
			ALBEDO += spec * scuffs(part,px) * 0.24;
		}
	}
}
