shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;
uniform float scattering;
varying flat float intensity;
void vertex() {
	float u = (float(INSTANCE_ID)+0.5)/18.0;
	float z = 0.06 + 2.3*u + 7.5*u*u;
	// Project each elliptical slice onto the view plane. The minimum
	// longitudinal radius bridges successive slices in a side view.
	vec3 axis = -MODELVIEW_MATRIX[2].xyz;
	vec2 along = length(axis.xy) > 0.001 ? normalize(axis.xy) : vec2(1.,0.);
	vec2 across = vec2(-along.y,along.x);
	float radius = 0.15 + z*0.30;
	float spacing = (2.3+15.0*u)/18.0;
	float width = mix(spacing*2.15, radius, axis.z*axis.z);
	vec2 offset = along * VERTEX.x * width + across * VERTEX.y * radius;
	offset.y *= 0.53;
	POSITION = PROJECTION_MATRIX * vec4(MODELVIEW_MATRIX[3].xy + offset*2.0, MODELVIEW_MATRIX[3].z, 1.0);
	float phase = 0.17 + 0.83*smoothstep(-0.2,0.95,axis.z);
	intensity = scattering * phase * (1.0-smoothstep(0.0,9.8,z)) * spacing / width;
}
void fragment() {
	vec2 p = UV*2.0-1.0;
	float weight = max(0.0,1.0-dot(p,p));
	ALBEDO = vec3(1.,0.88,0.68) * intensity;
	ALPHA = weight*weight*weight;
}
