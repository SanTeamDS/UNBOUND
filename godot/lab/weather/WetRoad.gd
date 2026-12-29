extends Node

const ROAD := preload("res://lab/grid.gdshader")
var _lab: Node
var _car: Node3D
var _floor: Node3D
var _grid: ShaderMaterial
var _course := ShaderMaterial.new()
var _night := false
var _rain := 0.0
var _wet := 0.0
var _quality := 1
var _noise: ImageTexture
var basins: RefCounted

func bind(lab: Node) -> void:
	_lab = lab
	_car = lab.car
	_floor = lab.get_node("Floor")
	var grid := _floor.get_node("Grid") as MeshInstance3D
	_grid = grid.get_active_material(0).duplicate()
	grid.material_override = _grid
	_course.shader = ROAD
	_course.set_shader_parameter("course", true)
	for mat: ShaderMaterial in [_grid,_course]:
		mat.set_shader_parameter("vehicle_id",lab.vehicle_id if "vehicle_id" in lab else 0)
	lab.child_entered_tree.connect(_on_child)
	var track := lab.get_node_or_null("TestCourse")
	if track:
		_on_child(track)
	apply_weather(_night, _rain, _wet, _quality)

func _on_child(child: Node) -> void:
	if child.name == "TestCourse":
		if child.is_node_ready():
			_attach_course(child)
		else:
			child.ready.connect(_attach_course.bind(child), CONNECT_ONE_SHOT)

func _attach_course(track: Node) -> void:
	for batch in track.get_children():
		if batch is MultiMeshInstance3D and batch.material_override is StandardMaterial3D:
			batch.material_override = _course

func apply_weather(night: bool, rain: float, wet: float, quality: int) -> void:
	_night = night
	_rain = clampf(rain, 0, 1)
	_wet = clampf(wet, 0, 1)
	_quality = clampi(quality, 0, 2)
	# Riverside samples its own basins. The hidden lab floor needs neither
	# generated noise nor live headlight transforms until it is selected.
	var active: bool = _grid != null and _floor.visible
	set_process(active and _wet > 0)
	if not active:
		return
	if _wet > 0 and not _noise:
		basins = preload("WaterMap.gd").new()
		if "water_map" in _car:
			_car.water_map = basins
		for material in [_grid, _course]:
			material.set_shader_parameter("basins", basins.texture)
		var noise := FastNoiseLite.new()
		noise.frequency = 0.041
		noise.fractal_octaves = 4
		var img := noise.get_seamless_image(256, 256)
		img.generate_mipmaps()
		_noise = ImageTexture.create_from_image(img)
	for mat: ShaderMaterial in [_grid, _course]:
		mat.set_shader_parameter("road_noise", _noise)
		mat.set_shader_parameter("night", night)
		mat.set_shader_parameter("rain", _rain)
		mat.set_shader_parameter("wet", _wet)
		mat.set_shader_parameter("quality", _quality)
	if is_processing():
		_process(0)

func set_wetness(value: float) -> void:
	_wet = clampf(value, 0.0, 1.0)
	_grid.set_shader_parameter("wet", _wet)
	_course.set_shader_parameter("wet", _wet)
	set_process(_wet > 0.0 and _floor.visible)

func _process(_delta: float) -> void:
	if not is_instance_valid(_car):
		return
	var pose := _car.get_global_transform_interpolated().affine_inverse()
	var lights := Vector3(float(_lab.headlights), float(_car.get("braking") == true), float(_car.get("gear") == -1))
	_grid.set_shader_parameter("to_car", pose)
	_grid.set_shader_parameter("lights", lights)
	_course.set_shader_parameter("to_car", pose)
	_course.set_shader_parameter("lights", lights)
