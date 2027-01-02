shader_type spatial;
render_mode skip_vertex_transform, blend_add, depth_draw_never, ambient_light_disabled, specular_disabled, fog_disabled;
uniform float scattering;
varying flat float intensity;
varying vec3 to_lamp;
void vertex() {
	float u = (float(INSTANCE_ID)+0.5)/18.0;
	float z = 0.06 + 2.3*u + 7.5*u*u;
	// Project each elliptical slice onto the view plane. The minimum
	// longitudinal radius bridges successive slices in a side view.
	vec3 axis = -normalize(MODELVIEW_MATRIX[2].xyz);
	vec2 along = length(axis.xy) > 0.001 ? normalize(axis.xy) : vec2(1.,0.);
	vec2 across = vec2(-along.y,along.x);
	float radius = 0.15 + z*0.30;
	float spacing = (2.3+15.0*u)/18.0;
	float width = mix(spacing*2.15, radius, axis.z*axis.z);
	vec2 offset = along * VERTEX.x * width + across * VERTEX.y * radius;
	offset.y *= 0.53;
	// Pass the actual view-space sample to the spot shadow lookup.
	VERTEX = MODELVIEW_MATRIX[3].xyz + vec3(offset*2.0, 0.0);
	NORMAL = vec3(0.,0.,1.);
	to_lamp = MODELVIEW_MATRIX[2].xyz*z - vec3(offset*2.0, 0.0);
	float phase = 0.17 + 0.83*smoothstep(-0.2,0.95,axis.z);
	intensity = scattering * phase * (1.0-smoothstep(0.0,9.8,z)) * spacing / width;
}
void fragment() {
	vec2 p = UV*2.0-1.0;
	float weight = max(0.0,1.0-dot(p,p));
	// The additive beam has no coverage beyond the elliptical slice.
	if (weight == 0.0) { discard; }
	ALBEDO = vec3(1.,0.88,0.68) * intensity;
	ALPHA = weight*weight*weight;
}
void light() {
	// Only the parent low beam lights this volume. Keep its cone and
	// shadow visibility, compensating the 0.56 distance falloff of Night.
	if (!LIGHT_IS_DIRECTIONAL && length(normalize(to_lamp) - LIGHT) < 0.005) {
		DIFFUSE_LIGHT += vec3(clamp(ATTENUATION * pow(length(to_lamp), 0.56), 0.0, 1.0));
	}
}
