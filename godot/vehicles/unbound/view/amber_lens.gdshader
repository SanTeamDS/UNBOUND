shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// A second pass on the actual amber surfaces. Offroad shares a single
// surface across both sides, including the two fender repeaters.
uniform bool left_on = false;
uniform bool right_on = false;
varying float local_x;
varying vec3 lateral_axis;

void vertex() {
	local_x = VERTEX.x;
	lateral_axis = normalize(MODELVIEW_MATRIX[0].xyz);
}

void fragment() {
	if (!(local_x < 0.0 ? left_on : right_on)) {
		discard;
	}
	// The far lens can project past the silhouette at grazing angles.
	// Attenuate its inward lobe while keeping both visible head-on.
	float inward = -sign(local_x) * dot(lateral_axis, VIEW);
	ALBEDO = vec3(4.5, 0.68, 0.008);
	ALPHA = 1.0 - smoothstep(0.55, 0.93, inward);
}
