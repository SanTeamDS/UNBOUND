shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;
uniform float mist;
global uniform vec4 weather_air;
void vertex() {
	// Billboard with normal depth testing. Keep the centre under the shade.
	MODELVIEW_MATRIX = mat4(vec4(1.,0.,0.,0.),vec4(0.,1.,0.,0.),vec4(0.,0.,1.,0.),MODELVIEW_MATRIX[3]);
	VERTEX.z += 0.13;
	VERTEX.xy *= 1.0 + .62*weather_air.w;
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = dot(p,p);
	float core = exp(-145.0 * r * (1.0+1.6*weather_air.w));
	float haze = exp(-10.0*r) * (1.0-smoothstep(0.6,1.0,r));
	ALBEDO = vec3(1.,0.68,0.32) * (core * 0.72 + haze * (0.042 + mist * 0.16 + .14*weather_air.w));
	ALPHA = 1.0 - smoothstep(27.0,58.0,length(VERTEX));
}
