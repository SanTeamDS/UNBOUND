extends RefCounted
const TEX = "res://game/world/slice_district/textures/"
const DRY_ROUGHNESS := 0.92

static func photo(key: String, tint: Color, repeats_per_metre: float, normal_strength: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = key
	material.albedo_color = tint
	material.albedo_texture = load(TEX + key + "_color.jpg")
	material.normal_texture = load(TEX + key + "_normal_tile.png")
	material.normal_scale = normal_strength
	material.roughness_texture = load(TEX + key + "_roughness_tile.png")
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.roughness = DRY_ROUGHNESS
	material.set_meta("dry_tint", tint)
	material.set_meta("dry_normal_scale", normal_strength)
	# World projection keeps the texel scale consistent on independently scaled batches.
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE * repeats_per_metre
	material.texture_repeat = true
	set_detail(material, 2)
	return material

static func set_detail(material: StandardMaterial3D, detail: int) -> void:
	material.normal_enabled = detail > 0
	material.texture_filter = (
		BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if detail == 2 and not OS.has_feature("mobile")
		else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	)

static func wet_asphalt(material: StandardMaterial3D, wetness: float) -> void:
	_wet_surface(material, wetness, Color("#858d96"), 0.32, 0.58)

static func wet_pavers(material: StandardMaterial3D, wetness: float) -> void:
	_wet_surface(material, wetness, Color("#a2a094"), 0.43, 0.78)

static func _wet_surface(material: StandardMaterial3D, wetness: float, wet_tint: Color, wet_roughness: float, wet_normal: float) -> void:
	var dry_tint: Color = material.get_meta("dry_tint")
	var dry_normal: float = material.get_meta("dry_normal_scale")
	material.albedo_color = dry_tint.lerp(wet_tint, wetness)
	material.roughness = lerpf(DRY_ROUGHNESS, wet_roughness, wetness)
	material.normal_scale = dry_normal * lerpf(1.0, wet_normal, wetness)
