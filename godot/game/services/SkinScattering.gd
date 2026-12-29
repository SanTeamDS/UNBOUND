extends RefCounted
## Per-instance surface overrides. The rig and its shared GLB stay untouched.
const FINISHES := {
	"Skin": ["skin", 0.26],
	"Check": ["flannel", 0.46],
	"Navy": ["jersey", 0.40],
}

static func apply(body: MeshInstance3D) -> void:
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	for surface in body.mesh.get_surface_count():
		var source := body.get_active_material(surface) as StandardMaterial3D
		if not source or not source.albedo_texture:
			continue
		var legacy := source.albedo_texture.resource_path == "res://native_assets/slice_human/skin.webp"
		var key := "Skin" if legacy else source.resource_name
		if not FINISHES.has(key) and key != "Indigo":
			continue
		var finish := source.duplicate() as StandardMaterial3D
		var tangents: bool = (body.mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_TANGENT) != 0
		if key == "Skin":
			finish.subsurf_scatter_enabled = forward
			if forward:
				finish.subsurf_scatter_skin_mode = true
				finish.subsurf_scatter_strength = 0.21
			else:
				finish.backlight_enabled = true
				finish.backlight = Color(0.17,0.08,0.05)
			finish.metallic_specular = 0.36
		elif tangents:
			# Follow the garment UVs through skinning. Denim uses the cross thread.
			finish.anisotropy_enabled = true
			finish.anisotropy = -0.32 if key == "Indigo" else (0.23 if key == "Check" else 0.17)
			finish.metallic_specular = 0.32
		# Legacy skin has different UVs. Indigo already has authored PBR maps.
		if not legacy and FINISHES.has(key):
			var path := "res://game/services/detail/" + str(FINISHES[key][0])
			if not source.normal_texture and tangents:
				finish.normal_texture = load(path + "_normal.png")
				finish.normal_enabled = true
				finish.normal_scale = 0.13 if key == "Skin" and not forward else FINISHES[key][1]
			if not source.roughness_texture:
				finish.roughness_texture = load(path + "_roughness.png")
				finish.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
				finish.roughness = minf(source.roughness / 0.85, 1.0)
		body.set_surface_override_material(surface, finish)
