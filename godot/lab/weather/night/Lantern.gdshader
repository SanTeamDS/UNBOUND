shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;
uniform float strength = 1.0;

void vertex() {
	MODELVIEW_MATRIX = mat4(vec4(1.,0.,0.,0.), vec4(0.,1.,0.,0.),
		vec4(0.,0.,1.,0.), MODELVIEW_MATRIX[3]);
}

void fragment() {
	vec2 p = UV - 0.5;
	float radius = length(p);
	float lamp = 1.0 - smoothstep(0.035, 0.065, length(p * vec2(0.65, 1.8)));
	float halo = exp(-10.0 * radius) * (1.0 - smoothstep(0.32, 0.5, radius));
	ALBEDO = vec3(5.0, 3.9, 2.35) * lamp + vec3(1.0, 0.57, 0.22) * halo;
	ALPHA = strength;
}
