shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform float strength = 0.6;

uniform vec4 tire_weight;
uniform float body_weight;
uniform vec2 track = vec2(0.85);
uniform float axle = 1.34;
varying vec2 floor_pos;
void vertex() { floor_pos = VERTEX.xz; }
void fragment() {
	vec2 p = abs(floor_pos);
	vec2 q = max(p - vec2(0.52, 1.48), vec2(0.0));
	float body = 1.0 - smoothstep(0.05, 0.92, length(q));
	bool front = floor_pos.y < 0.0;
	vec2 weights = front ? tire_weight.xy : tire_weight.zw;
	float weight = floor_pos.x < 0.0 ? weights.x : weights.y;
	vec2 wheel = (p - vec2(front ? track.x : track.y, axle)) / vec2(0.26, 0.36);
	float tire = 1.0 - smoothstep(0.12, 1.0, length(wheel));
	ALBEDO = vec3(0.006, 0.009, 0.015);
	ALPHA = min(0.94, strength * (1.04 * body * body_weight + 0.82 * tire * weight));
}
