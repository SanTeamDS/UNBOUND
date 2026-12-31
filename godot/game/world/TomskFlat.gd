extends StaticBody3D
## OSM relation 7261645. See tools/tomsk_bounds.py for the local metric grid.
const SIZE := Vector2(19827.137455, 21293.931121)
const CENTER_E := -695.647442169
const CENTER_N := 0.156517623

static func from_projected(easting: float, northing: float) -> Vector3:
	return Vector3(easting - CENTER_E, 0, CENTER_N - northing)

static func outside(point: Vector3) -> bool:
	return absf(point.x) > SIZE.x * 0.5 or absf(point.z) > SIZE.y * 0.5

func _init() -> void:
	name = "TomskFlat"
	collision_layer = 33
	collision_mask = 2
	set_meta("surface", "dry")
	var box := BoxShape3D.new()
	box.size = Vector3(SIZE.x, 1, SIZE.y)
	var support := CollisionShape3D.new()
	support.shape = box
	support.position.y = -0.5
	add_child(support)

	var ground := PlaneMesh.new()
	ground.size = SIZE
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("999999")
	mat.roughness = 1.0
	ground.material = mat
	var surface := MeshInstance3D.new()
	surface.mesh = ground
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(surface)
