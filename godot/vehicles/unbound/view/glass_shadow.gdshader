shader_type spatial;
render_mode cull_disabled, unshaded;

// Extra pass on the existing window surfaces, including the moving Sport door.
// The regular material owns the visible tint and wet reflections.
void vertex() {
	if (IN_SHADOW_PASS) {
		POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	} else {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
}

void fragment() {
	// Keep the original solid silhouette in orthographic sun cascades.
	// Half coverage in spot shadow texels, filtered by PCF. Both side
	// windows share the pattern so the result is independent of mesh splits.
	if (PROJECTION_MATRIX[3].w == 0.0 && (int(FRAGCOORD.x) + int(FRAGCOORD.y)) % 2 == 0) {
		discard;
	}
}
