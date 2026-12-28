extends Node3D

# Keep the lab's contact shadow (9 mm) above the test surfaces.
const ROAD := 0.006
const ENTRY := -36.0
const LENGTH := 240.0
const INK := Color("17283a")
const ORANGE := Color("ff8024")
const WHITE := Color("f5f8ff")
const ICE := Color("74d5f3")
const DRY := Color("ced3d7")

var boxes: Array[Transform3D] = []
var colors: Array[Color] = []

func _ready() -> void:
	_lane(-16, "Мокрый бетон", "wet", Color("3c617c"))
	_lane(-8, "Гравий", "gravel", Color("b18c64"))
	_lane(0, "Бетон / лёд", "dry", DRY, true)
	_lane(8, "Трава", "grass", Color("54884d"))
	_lane(16, "Лёд", "ice", ICE)
	_slalom()
	_circle()
	_obstacles()
	_batch(BoxMesh.new(), boxes, colors)
	boxes.clear()
	colors.clear()

# Group geometry that can be culled together.
func _batch(mesh: Mesh, poses: Array[Transform3D], tints: Array[Color]) -> MultiMeshInstance3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.86
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = mesh
	batch.instance_count = poses.size()
	for i in poses.size():
		batch.set_instance_transform(i, poses[i])
		batch.set_instance_color(i, tints[i])
	var visual := MultiMeshInstance3D.new()
	visual.multimesh = batch
	visual.material_override = material
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(visual)
	return visual

func _box(center: Vector3, size: Vector3, tint: Color, axes := Basis.IDENTITY, surface := "") -> void:
	boxes.append(Transform3D(axes * Basis.from_scale(size), center))
	colors.append(tint)
	if surface.is_empty():
		return
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 2
	body.set_meta("surface", surface)
	body.transform = Transform3D(axes, center)
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	add_child(body)

func _sign(x: float, title: String, accent: Color, z := ENTRY) -> void:
	const HEIGHT := 3.12
	var board := _batch(BoxMesh.new(), [
		Transform3D(Basis.from_scale(Vector3(7.4, 1.24, 0.08)), Vector3.ZERO),
		Transform3D(Basis.from_scale(Vector3(7.4, 0.16, 0.08)), Vector3.DOWN * 0.7)
	], [INK, accent])
	board.position = Vector3(x, HEIGHT, z)
	var label := Label3D.new()
	label.position = Vector3.BACK * 0.06
	label.text = title
	label.font_size = 64
	label.outline_size = 0
	var width := ThemeDB.fallback_font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x
	label.pixel_size = minf(0.013, 6.95 / width)
	label.double_sided = false
	board.add_child(label)
	# Range culling uses the world AABB center. Align both centers so the
	# board, accent and text disappear together even on an oblique approach.
	var bounds := AABB(Vector3(-3.8, -0.8, -0.1), Vector3(7.6, 1.6, 0.2))
	board.custom_aabb = bounds
	label.custom_aabb = AABB(bounds.position - label.position, bounds.size)
	for part: GeometryInstance3D in [board, label]:
		part.visibility_range_begin = 12.0
		part.visibility_range_end = 110.0

func _lane(x: float, title: String, surface: String, tint: Color, split := false) -> void:
	_sign(x, title, ICE if split else tint)
	var center := Vector3(x, ROAD - 0.1, ENTRY - LENGTH / 2)
	if split:
		var half := Vector3(3.5, 0.2, LENGTH)
		_box(center + Vector3.LEFT * 1.75, half, tint, Basis.IDENTITY, surface)
		_box(center + Vector3.RIGHT * 1.75, half, ICE, Basis.IDENTITY, "ice")
	else:
		_box(center, Vector3(7, 0.2, LENGTH), tint, Basis.IDENTITY, surface)
	# Outside the wheel paths, ticks every 10 m with longer marks every 50 m.
	for side in [-1, 1]:
		_box(Vector3(x + side * 3.6, 0, center.z), Vector3(0.14, 0.012, LENGTH), INK)
		for d in range(0, int(LENGTH), 10):
			var major := d % 50 == 0
			var w := 0.85 if major else 0.38
			_box(Vector3(x + side * (3.5 - w / 2), 0.006, ENTRY - d - 0.2),
				Vector3(w, 0.012, 0.32), ORANGE if major else WHITE)

func _slalom() -> void:
	_sign(-27, "Слалом", ORANGE)
	var poses: Array[Transform3D] = []
	var tints: Array[Color] = []
	var cone := CylinderMesh.new()
	cone.radial_segments = 8
	cone.rings = 0
	cone.height = 0.9
	cone.bottom_radius = 0.3
	cone.top_radius = 0.06
	# Soft markers have no physics. Chevrons alternate left and right.
	for i in 9:
		var z := -52.0 - i * 18
		var side := 1 if i % 2 else -1
		poses.append(Transform3D(Basis.IDENTITY, Vector3(-27, 0.5, z)))
		tints.append(ORANGE)
		_box(Vector3(-27, 0.025, z), Vector3(0.78, 0.05, 0.78), INK)
		_box(Vector3(-27, 0.48, z), Vector3(0.38, 0.14, 0.38), WHITE)
		for s in [-1, 1]:
			_box(Vector3(-27 + side * 2.5 + s * 0.42, 0, z + 2),
				Vector3(1.25, 0.012, 0.32), INK, Basis(Vector3.UP, -s * PI / 4))
	_batch(cone, poses, tints)

func _circle() -> void:
	_sign(-68, "Круг R30 м", ORANGE, -60)
	for i in 96:
		var axes := Basis(Vector3.UP, TAU * i / 96)
		var center := Vector3(-68, 0, -96)
		_box(center + axes.z * 30, Vector3(1.28, 0.012, 0.2), INK, axes)
		for radius in [27, 33]:
			_box(center + axes.z * radius, Vector3(2 * radius * tan(PI / 96), 0.012, 0.18),
				ORANGE if i % 2 else INK, axes)

# Position the top face by its endpoints, so the first edge starts flush.
func _slope(x: float, z: float, run: float, start: float, end: float) -> void:
	var axes := Basis(Vector3.RIGHT, atan2(end - start, run))
	var top := Vector3(x, (start + end) / 2, z - run / 2)
	var size := Vector3(7, 0.4, Vector2(run, end - start).length())
	_box(top - axes.y * 0.2, size, INK, axes, "dry")
	for side in [-1, 1]:
		_box(top + Vector3.RIGHT * side * 3.25 + axes.y * 0.006,
			Vector3(0.22, 0.012, size.z), ORANGE, axes)

func _obstacles() -> void:
	_sign(26, "Рампа", ORANGE)
	_slope(26, -60, 10, 0, 2.5)
	_sign(36, "Уклон 15%", ORANGE)
	_slope(36, -60, 20, 0, 3)
	_box(Vector3(36, 1.5, -85), Vector3(7, 3, 10), INK, Basis.IDENTITY, "dry")
	_slope(36, -90, 20, 3, 0)
	for i in 3:
		var x := 46 + i * 10
		var h := (i + 1) * 0.05
		_sign(x, "Бордюр %d см" % ((i + 1) * 5), ORANGE)
		_box(Vector3(x, h / 2, -64), Vector3(7, h, 8), INK, Basis.IDENTITY, "dry")
		for n in range(-3, 4, 2):
			_box(Vector3(x + n, h, -60.3), Vector3(1, 0.012, 0.55), ORANGE)
	_sign(76, "Полицейский", ORANGE)
	_slope(76, -60, 0.8, 0, 0.1)
	_slope(76, -60.8, 0.8, 0.1, 0)
	_sign(86, "Стена", ORANGE)
	_box(Vector3(86, 1.5, -95), Vector3(8, 3, 1), INK, Basis.IDENTITY, "dry")
	for i in 8:
		_box(Vector3(82.5 + i, 1.5, -94.49), Vector3(0.5, 2, 0.015), ORANGE,
			Basis(Vector3.BACK, -0.35))
