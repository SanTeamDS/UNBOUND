extends Node3D

# Supports are visual only. Keep the lanes, signs and obstacle approaches clear.
const HEIGHT := 8.2
const REACH := 2.8
const WARM := Color("ffdfa9")
const POWER := 3.8
var _supports: Array[Transform3D] = []
var _tints: Array[Color] = []
var _heads: Array[Transform3D] = []
var _spots: Array[SpotLight3D] = []
var _glow := ShaderMaterial.new()
var _strength := 0.0
var _limit := 0
var _last := Vector3.INF

func _ready() -> void:
	set_process(false)
	for side in [-1, 1]:
		_post(Vector3(11 * side, 0, -13), Vector3.LEFT * side)
		for i in 9:
			_post(Vector3(20.8 * side, 0, -30 - i * 30), Vector3.LEFT * side)
	for i in 8:
		var axis := Vector3.BACK.rotated(Vector3.UP, TAU * i / 8.0)
		_post(Vector3(-68, 0, -96) + axis * 36.0, -axis)
	for i in 6:
		_post(Vector3(-34, 0, -46 - i * 32), Vector3.RIGHT)
	for x in [31, 51, 71, 91]:
		_post(Vector3(x, 0, -52), Vector3.FORWARD)
		_post(Vector3(x, 0, -94), Vector3.BACK)
	var steel := StandardMaterial3D.new()
	steel.vertex_color_use_as_albedo = true
	steel.roughness = 0.56
	_batch(BoxMesh.new(), steel, _supports, _tints)
	_glow.shader = preload("res://lab/weather/night/Lantern.gdshader")
	var quad := QuadMesh.new()
	quad.size = Vector2(4.6, 4.6)
	_batch(quad, _glow, _heads, [])

func _post(foot: Vector3, inward: Vector3) -> void:
	var axes := Basis.looking_at(inward)
	var head := foot + Vector3.UP * HEIGHT + inward * REACH
	_part(foot + Vector3.UP * 0.45, axes, Vector3(0.38, 0.9, 0.38), Color("323b49"))
	_part(foot + Vector3.UP * 0.92, axes, Vector3(0.39, 0.14, 0.39), Color("ff993c"))
	_part(foot + Vector3.UP * HEIGHT * 0.5, axes, Vector3(0.18, HEIGHT, 0.18), Color("677483"))
	_part(head - inward * 1.4, axes, Vector3(0.15, 0.15, 3.0), Color("677483"))
	_part(head, axes, Vector3(0.66, 0.23, 1.55), Color("313f52"))
	_heads.append(Transform3D(Basis.IDENTITY, head + Vector3.DOWN * 0.16))
	var spot := SpotLight3D.new()
	spot.position = head + Vector3.DOWN * 0.18
	spot.basis = Basis.looking_at(Vector3.DOWN + inward * 0.83)
	spot.light_color = WARM
	spot.spot_angle = 57.0
	spot.spot_angle_attenuation = 0.90
	spot.spot_range = 31.0
	spot.spot_attenuation = 0.85
	spot.light_specular = 0.55
	spot.distance_fade_enabled = true
	spot.distance_fade_length = 22.0
	spot.visible = false
	add_child(spot)
	_spots.append(spot)

func _part(center: Vector3, axes: Basis, size: Vector3, tint: Color) -> void:
	_supports.append(Transform3D(axes * Basis.from_scale(size), center))
	_tints.append(tint)

func _batch(mesh: Mesh, material: Material, poses: Array[Transform3D], colors: Array[Color]) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = not colors.is_empty()
	batch.mesh = mesh
	batch.instance_count = poses.size()
	for i in poses.size():
		batch.set_instance_transform(i, poses[i])
		if batch.use_colors:
			batch.set_instance_color(i, colors[i])
	var visual := MultiMeshInstance3D.new()
	visual.multimesh = batch
	visual.material_override = material
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(visual)

func configure(level: int) -> void:
	# Keep mobile's local-light budget small, while Forward+ can illuminate the
	# nearest stretch of roadway with a few real sources.
	_limit = [2, 4, 4][level] if RenderingServer.get_current_rendering_method() == "mobile" else [4, 8, 12][level]
	for light in _spots:
		light.distance_fade_begin = [35.0, 62.0, 100.0][level]
	_last = Vector3.INF
	set_process(_limit > 0 and _strength > 0.0)

func set_strength(value: float) -> void:
	_strength = value
	_glow.set_shader_parameter("strength", value)
	set_process(_limit > 0 and value > 0.0)
	if is_processing():
		_last = Vector3.INF
		_process(0.0)
	else:
		for light in _spots:
			light.visible = value > 0.0
			light.light_energy = value * POWER

func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return
	var eye := to_local(camera.global_position)
	if eye.distance_squared_to(_last) < 0.25:
		return
	_last = eye
	_spots.sort_custom(func(a: SpotLight3D, b: SpotLight3D) -> bool:
		return eye.distance_squared_to(a.position) < eye.distance_squared_to(b.position))
	# Fade a retiring light before another takes its place.
	var edge := eye.distance_to(_spots[_limit].position)
	for i in _spots.size():
		var light := _spots[i]
		light.visible = i < _limit
		if light.visible:
			light.light_energy = POWER * _strength * smoothstep(0.0, 6.0, edge - eye.distance_to(light.position))
