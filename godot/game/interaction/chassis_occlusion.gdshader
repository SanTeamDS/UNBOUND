shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never, fog_disabled;
uniform vec2 half_axles;
void fragment() {
	vec2 p = abs(UV*2.0-1.0)*(half_axles+vec2(0.65,1.0));
	vec2 axle = p-half_axles;
	vec2 edge = max(axle+vec2(0.26,0.0),vec2(0.0))*vec2(1.16,1.02);
	float chassis = 1.0-smoothstep(0.06,0.94,length(edge));
	float tire = 1.0-smoothstep(0.06,0.36,length(axle*vec2(1.25,0.88)));
	ALBEDO = vec3(0.0);
	ALPHA = (0.50*chassis+0.36*tire)*(1.0-smoothstep(25.0,47.0,length(VERTEX)));
}
