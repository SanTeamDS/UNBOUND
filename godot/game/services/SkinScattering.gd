extends RefCounted
## Forward+ surface overrides. The rig and its shared GLB stay untouched.
const FINISHES := {
	"Skin": ["skin", 0.19],
	"Check": ["flannel", 0.33],
	"Navy": ["jersey", 0.30],
}

static func apply(body: MeshInstance3D) -> void:
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		return
	for surface in body.mesh.get_surface_count():
		var source := body.get_active_material(surface) as StandardMaterial3D
		if not source or not source.albedo_texture:
			continue
		var legacy := source.albedo_texture.resource_path == "res://native_assets/slice_human/skin.webp"
		var key := "Skin" if legacy else source.resource_name
		if not FINISHES.has(key):
			continue
		var finish := source.duplicate() as StandardMaterial3D
		if key == "Skin":
			finish.subsurf_scatter_enabled = true
			finish.subsurf_scatter_skin_mode = true
			finish.subsurf_scatter_strength = 0.16
		if not legacy:
			var path := "res://game/services/detail/" + str(FINISHES[key][0])
			if not source.normal_texture and body.mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_TANGENT:
				finish.normal_texture = load(path + "_normal.png")
				finish.normal_enabled = true
				finish.normal_scale = FINISHES[key][1]
			if not source.roughness_texture:
				finish.roughness_texture = load(path + "_roughness.png")
				finish.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
				# Compensate for the average value in the authored roughness map.
				finish.roughness = minf(source.roughness / 0.85, 1.0)
		body.set_surface_override_material(surface, finish)
