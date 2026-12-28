extends RefCounted
## Preserve the rig's texture maps and leave shared body resources untouched.
static func apply(body: MeshInstance3D) -> void:
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		return
	for surface in body.mesh.get_surface_count():
		var source := body.get_active_material(surface) as StandardMaterial3D
		if not source or not source.albedo_texture:
			continue
		if source.albedo_texture.resource_path != "res://native_assets/slice_human/skin.webp":
			continue
		var skin := source.duplicate() as StandardMaterial3D
		skin.subsurf_scatter_enabled = true
		skin.subsurf_scatter_skin_mode = true
		skin.subsurf_scatter_strength = 0.16
		body.set_surface_override_material(surface, skin)
