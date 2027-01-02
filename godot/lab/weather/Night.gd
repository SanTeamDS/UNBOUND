extends Node3D

signal weather_applied

enum { DAY, NIGHT, DAWN, SUNSET, CYCLE }
const CYCLE_SECONDS := 180.0
const StreetLights := preload("res://lab/weather/night/StreetLights.gd")

var host: Node
var sun: DirectionalLight3D
var env: Environment
var sky: ShaderMaterial
var day_rotation: Vector3
var day_color: Color
var day_energy: float
var ambient: Color
var ambient_energy: float
var sky_mix: float
var sky_process: int
var markers: MultiMeshInstance3D
var marker_quality := -1
var fill := Node3D.new()
var cabin := OmniLight3D.new()
var rear_emission: Color
var _vehicle_visuals:Dictionary={}
var street_lights: StreetLights
var _mode := DAY
var _phase := 0.0
var _cycle_dark := false
var _elapsed := 0.0
var _clouds := 0.0
var sky_cover_override := -1.0
var _wet := 0.0
var _level := 1
var _dark := false
var _sky_weather := Vector3.INF
var _sky_light := Vector3.INF

func bind(lab: Node) -> void:
	host = lab
	sun = lab.get_node("Sun")
	env = lab.get_node("World").environment
	sky = env.sky.sky_material
	_sky_weather = Vector3.INF
	_sky_light = Vector3.INF
	day_rotation = sun.rotation
	day_color = sun.light_color
	day_energy = sun.light_energy
	ambient = env.ambient_light_color
	ambient_energy = env.ambient_light_energy
	sky_mix = env.ambient_light_sky_contribution
	sky_process = env.sky.process_mode
	_bind_fill(lab.car.get_node("VisualBody/Shell"))
	_bind_cabin(lab)
	rear_emission = host.view.rear.emission
	_vehicle_visuals[lab.car]=[fill,cabin,rear_emission]
	set_process(false)

func rebind_vehicle(lab:Node)->void:
	# Leave each original vehicle material/mesh untouched; retain each set
	# of presentation lights once, with only the active set enabled.
	fill.hide();cabin.hide()
	if not _vehicle_visuals.has(lab.car):
		fill=Node3D.new();cabin=OmniLight3D.new()
		_bind_fill(lab.car.get_node("VisualBody/Shell"))
		_bind_cabin(lab)
		rear_emission=lab.view.rear.emission
		_vehicle_visuals[lab.car]=[fill,cabin,rear_emission]
	else:
		var record:Array=_vehicle_visuals[lab.car]
		fill=record[0];cabin=record[1];rear_emission=record[2]
	cabin.show()
	fill.visible=_dark
	_update_light()

func set_time_mode(mode: int) -> void:
	mode = clampi(mode, DAY, CYCLE)
	if _mode == mode:
		return
	_mode = mode
	_phase = 0.0
	_elapsed = 0.0
	_cycle_dark = false
	# Spread radiance filtering over multiple frames while the sky is moving.
	env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL if mode == CYCLE else sky_process
	set_process(mode == CYCLE)

func get_cycle_phase() -> float:
	return _phase

func restore_cycle_phase(value: float) -> void:
	# Cancel restores the host's night flag and manual lamps independently.
	if _mode != CYCLE:
		return
	_phase = fposmod(value, 1.0)
	_elapsed = 0.0
	_cycle_dark = _is_dark_phase()
	apply_weather(_cycle_dark, _clouds, _wet, _level)

func _is_dark_phase() -> bool:
	return _phase >= 0.20 and _phase < 0.80

func _process(delta: float) -> void:
	_phase = fposmod(_phase + delta / CYCLE_SECONDS, 1.0)
	_elapsed += delta
	# The host may immediately call set_time_mode and apply_weather again.
	var active := _is_dark_phase()
	if active != _cycle_dark:
		_cycle_dark = active
		host.set_cycle_night(active)
		return
	if _elapsed >= 1.0 / 15.0:
		_elapsed = fmod(_elapsed, 1.0 / 15.0)
		_update_light()

func apply_weather(night: bool, rain: float, wet: float, quality: int) -> void:
	_clouds = clampf(rain, 0.0, 1.0)
	_wet = clampf(wet, 0.0, 1.0)
	_level = clampi(quality, 0, 2)
	_dark = _cycle_dark if _mode == CYCLE else night
	# Reapplying vehicle or view settings must not invalidate sky radiance.
	# Keep the dynamic light and weather inputs independent.
	var cover := sky_cover_override if sky_cover_override >= 0.0 else _clouds
	var weather := Vector3(float(_dark), cover, _level)
	if _sky_weather != weather:
		sky.set_shader_parameter("night", _dark)
		sky.set_shader_parameter("cloud_cover", cover)
		sky.set_shader_parameter("detail", _level)
		_sky_weather = weather
	# VehicleView owns visibility, including the manual L override.
	for beam: SpotLight3D in host.view.beams:
		beam.light_color = Color("fff3dc")
		beam.rotation_degrees = Vector3(-5.0, signf(beam.position.x) * 1.8, 0)
		beam.spot_angle = 23.0
		beam.spot_angle_attenuation = 1.65
		beam.spot_range = [28.0, 32.0, 34.0][_level]
		beam.spot_attenuation = 0.56
	fill.visible = _dark
	_update_course(_dark, _level)
	_update_light()
	weather_applied.emit()

func _update_light() -> void:
	# Noon, sunset, midnight and sunrise lie at successive quarter turns.
	var morning := _mode == DAWN or (_mode == CYCLE and _phase > 0.5)
	var t := minf(_phase, 1.0 - _phase)
	if _mode != CYCLE:
		t = 0.25 if _mode in [DAWN, SUNSET] else (0.5 if _dark else 0.0)
	var evening := smoothstep(0.02, 0.25, t)
	var moon := smoothstep(0.25, 0.40, t)
	var lamps := smoothstep(0.20, 0.28, t)
	var low_sun := Vector3(deg_to_rad(-5.0), deg_to_rad(-161 if morning else -199), 0.0)
	var moon_rotation := Vector3(deg_to_rad(-24), deg_to_rad(-152), 0.0)
	sun.rotation = day_rotation.lerp(low_sun, evening).lerp(moon_rotation, moon)
	var warm := Color("ffbe91") if morning else Color("ff8545")
	var twilight := Color("9096c3") if morning else Color("aa7d9e")
	var cover := sky_cover_override if sky_cover_override >= 0.0 else _clouds
	var direct := day_color.lerp(warm, evening).lerp(Color("d4e4ff"), cover)
	sun.light_color = direct.lerp(Color("99bcff"), moon)
	sun.light_energy = lerpf(lerpf(day_energy, 1.10, evening), 0.23, moon) * (1.0 - 0.84 * cover)
	var diffuse := ambient.lerp(twilight, evening).lerp(Color("b2c2d4"), cover * (1.0 - 0.5 * evening))
	env.ambient_light_color = diffuse.lerp(Color("68789b"), moon)
	env.ambient_light_energy = lerpf(lerpf(ambient_energy, 0.44, evening) + cover * 0.11, 0.29, moon)
	env.ambient_light_sky_contribution = lerpf(lerpf(sky_mix, 0.40, evening), 0.32, moon)
	cabin.light_color = diffuse.lerp(Color("ffd6ac"), lamps)
	cabin.light_energy = lerpf(0.38 + 0.10 * _clouds, 0.16, lamps)
	if env.volumetric_fog_enabled:
		env.volumetric_fog_density = 0.00022 + 0.00055 * evening + 0.0032 * _clouds
		env.volumetric_fog_albedo = Color("e4edff").lerp(twilight, 0.24 * evening)
	var lighting := Vector3(evening * (1.0 - moon), float(morning), moon)
	if _sky_light != lighting:
		sky.set_shader_parameter("twilight", evening * (1.0 - moon))
		sky.set_shader_parameter("morning", morning)
		sky.set_shader_parameter("moon_weight", moon)
		_sky_light = lighting
	for beam: SpotLight3D in host.view.beams:
		beam.light_energy = lerpf(5.0, 11.0, lamps) * (1.0 + 0.04 * _wet)
	host.view.rear.emission = rear_emission.lerp(Color(1.65, 0.10, 0.035), lamps)
	fill.get_child(0).light_energy = 0.72 * lamps
	fill.get_child(1).mesh.material.set_shader_parameter("strength", lamps)
	if is_instance_valid(street_lights):
		street_lights.set_strength(lamps)

func _update_course(night: bool, level: int) -> void:
	var course := host.get_node_or_null("TestCourse")
	if not course:
		street_lights = null
		markers = null
		return
	if not is_instance_valid(street_lights) or street_lights.get_parent() != course:
		street_lights = null
		if night or _mode == CYCLE:
			street_lights = StreetLights.new()
			street_lights.name = "StreetLights"
			course.add_child(street_lights)
	if street_lights:
		if night or _mode == CYCLE:
			street_lights.configure(level)
		else:
			course.remove_child(street_lights)
			street_lights.queue_free()
			street_lights = null
	if is_instance_valid(markers) and markers.get_parent() == course:
		if night and marker_quality == level:
			return
		course.remove_child(markers)
		markers.queue_free()
		markers = null
	if not night:
		return
	# One instanced draw for the whole course, no additional light or shadow passes.
	var positions: Array[Vector3] = []
	var colors: Array[Color] = []
	var orange := Color(2.6,0.64,0.085)
	var ice := Color(0.36,1.3,2.1)
	for x in range(-20,21,8):
		for d in range(0,241,20 if level == 0 else 10):
			positions.append(Vector3(x,0.022,-36-d))
			colors.append(orange if d % 50 == 0 else ice)
	for i in 9:
		positions.append(Vector3(-27,0.925,-52-i*18))
		colors.append(orange)
	for i in 32:
		var axis := Vector3.BACK.rotated(Vector3.UP,TAU*i/32)
		positions.append(Vector3(-68,0.022,-96) + axis*33)
		colors.append(orange)
	for side in [-1,1]:
		for x in [26,36]:
			for i in 6:
				var fraction := i / 5.0
				positions.append(Vector3(x + side*3.25, 0.045 + (2.5 if x == 26 else 3.0)*fraction,
					-60 - (10 if x == 26 else 20)*fraction))
				colors.append(orange)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	var box := BoxMesh.new()
	box.size = Vector3(0.17,0.042,0.22)
	box.material = preload("res://lab/weather/night/Marker.tres")
	batch.mesh = box
	batch.instance_count = positions.size()
	for i in positions.size():
		batch.set_instance_transform(i,Transform3D(Basis.IDENTITY,positions[i]))
		batch.set_instance_color(i,colors[i])
	markers = MultiMeshInstance3D.new()
	markers.name = "NightMarkers"
	markers.multimesh = batch
	markers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	course.add_child(markers)
	marker_quality = level




func _bind_cabin(lab: Node) -> void:
	const INTERIOR := 1 << 16
	var body: Node3D = lab.car.get_node("VisualBody")
	# Hatch and Offroad share the interior and exterior in a single mesh.
	# Keep the diffuse light short enough to reach the dash and wheel.
	for part in body.find_children("*", "GeometryInstance3D", true, false):
		part.layers |= INTERIOR
	cabin.name = "CabinBounce"
	cabin.light_cull_mask = INTERIOR
	cabin.light_specular = 0.0
	cabin.light_indirect_energy = 0.0
	cabin.light_volumetric_fog_energy = 0.0
	cabin.omni_range = 1.12
	cabin.omni_attenuation = 0.75
	cabin.position = lab.rig.eye / body.scale + Vector3(0.22, -0.07, -0.29)
	body.add_child(cabin)

func _bind_fill(shell: MeshInstance3D) -> void:
	const BODY_LAYER := 1 << 17
	shell.layers |= BODY_LAYER
	shell.add_child(fill)
	fill.name = "NightFill"
	fill.visible = false
	var light := OmniLight3D.new()
	light.light_cull_mask = BODY_LAYER
	light.position = Vector3(1.45,3.8,3.5)
	light.light_color = Color("e2edff")
	light.light_energy = 0.72
	light.light_specular = 0.18
	light.light_volumetric_fog_energy = 0.0
	light.omni_range = 9.0
	light.omni_attenuation = 0.32
	fill.add_child(light)
	# A depth-tested halo follows each lamp even when the viewport has no bloom.
	var quad := QuadMesh.new()
	quad.size = Vector2(0.91,0.42)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://lab/weather/night/Halo.gdshader")
	quad.material = mat
	for side in [-1,1]:
		var halo := MeshInstance3D.new()
		halo.mesh = quad
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		halo.position = Vector3(0.59*side,0.888,1.99)
		if "hatch" in host and host.hatch: halo.position = Vector3(0.79*side,0.88,1.853)
		if "offroad" in host and host.offroad: halo.position = Vector3(0.88*side,1.51,2.16)
		halo.rotation = Vector3(-0.25,0.34*side,0.035*side)
		fill.add_child(halo)

