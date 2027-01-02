# Adapted from the original UNBOUND lab/weather/Rain.gd; original lab unchanged.
extends Node3D

const FALL := preload("res://lab/weather/rain/fall.gdshader")
const GLASS := preload("res://lab/weather/rain/glass.gdshader")
const WIPERS := preload("res://lab/weather/rain/wipers.gdshader")
const SPRAY := preload("res://lab/weather/rain/spray.gdshader")
const SOUND := "res://lab/weather/rain/rain.res"
const DROP_COUNTS := [640, 1120, 1640]
const WINDSHIELD_LAYER := 1 << 18
enum { AUTO, OFF, SLOW, FAST }

var _host: Node
var _car: RigidBody3D
var _fall: MultiMeshInstance3D
var _glass: MultiMeshInstance3D
var _wipers: MultiMeshInstance3D
var _spray: MultiMeshInstance3D
var _sound: AudioStreamPlayer
var _envelope := preload("res://game/audio_fx/RainEnvelope.gd").new()
var _rain := 0.0
var _wet := 0.0
var _night := false
var _quality := 1
var _wiper_mode := AUTO
var _phase := 0.0
var _travel := 0.0
var _parked := 0.0
var _rate := 0.65
var _clock := 0.0
var _next := 0
var _last := -1.0
var _emit := 0.0
var _rng := RandomNumberGenerator.new()

func bind(host: Node) -> void:
	_host = host
	_rng.seed = 23948
	top_level = true
	global_transform = Transform3D.IDENTITY
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	set_process(false)

func set_vehicle(vehicle: RigidBody3D) -> void:
	if _car == vehicle:
		return
	_car = vehicle
	if _glass: _glass.hide()
	if _wipers: _wipers.hide()
	_phase = 0.0
	_travel = 0.0
	_parked = 0.0
	if _spray: _clear()
	_set_water(_wet)
	_update_processing()

func _batch(shader: Shader, count: int) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	var mat := ShaderMaterial.new()
	mat.shader = shader
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.multimesh = MultiMesh.new()
	node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	node.multimesh.use_custom_data = true
	node.multimesh.mesh = QuadMesh.new()
	node.multimesh.instance_count = count
	node.custom_aabb = AABB(Vector3.ONE*-20, Vector3.ONE*40)
	for i in count:
		node.multimesh.set_instance_transform(i, Transform3D.IDENTITY)
		node.multimesh.set_instance_custom_data(i, Color(_rng.randf(),_rng.randf(),_rng.randf(),_rng.randf()))
	node.hide()
	add_child(node)
	return node

func apply_weather(night: bool, rain: float, wet: float, quality: int) -> void:
	_night = night
	_rain = clampf(rain,0,1)
	_quality = clampi(quality,0,2)
	if _rain > 0:
		if not _fall:
			_fall = _batch(FALL,6800)
			_glass = _batch(GLASS,DROP_COUNTS.back())
			_glass.layers = WINDSHIELD_LAYER
			_glass.material_override.render_priority = 100
			_sound = AudioStreamPlayer.new()
			add_child(_sound)
		_fall.multimesh.visible_instance_count = ceili([2100,4200,6800][_quality]*sqrt(_rain))
		_glass.multimesh.visible_instance_count = ceili(DROP_COUNTS[_quality]*sqrt(_rain))
		_fall.material_override.set_shader_parameter("strength",(0.34 if night else 0.58)*sqrt(_rain))
		_glass.material_override.set_shader_parameter("strength",(0.81 if night else 0.97)*pow(_rain,0.22))
		_fall.show()
	elif _fall:
		_fall.hide()
		_glass.hide()
		if _sound.bus == &"UF Ambience": _envelope.release(_sound)
		else: _stop_sound()
	if _wipers:
		_wipers.material_override.set_shader_parameter("night", _night)
	_set_water(clampf(wet,0,1))
	_update_processing()

func set_wetness(value: float) -> void:
	var water := clampf(value, 0.0, 1.0)
	if water == _wet:
		return
	var changed := (water > 0) != (_wet > 0)
	_set_water(water)
	if changed:
		_update_processing()

func _set_water(water: float) -> void:
	_wet = water
	if _wet > 0 and is_instance_valid(_car):
		if not _spray:
			_spray = _batch(SPRAY,112)
			_spray.custom_aabb = AABB(_car.global_position-Vector3.ONE*44,Vector3.ONE*88)
			_spray.multimesh.visible_instance_count = 0
		_spray.material_override.set_shader_parameter("strength",(0.16 if _night else 0.33)*_wet)
	elif _spray:
		_clear()

func set_wiper_mode(mode: int) -> void:
	_wiper_mode = clampi(mode, AUTO, FAST)
	_update_processing()

func _update_processing() -> void:
	var active := _rain > 0 or (is_instance_valid(_car) and _wiper_mode >= SLOW)
	if not active:
		_phase = 0.0
		_travel = 0.0
		_parked = 0.0
		if _wipers:
			_wipers.hide()
	set_process(active or (_wet > 0 and is_instance_valid(_car)))

func _update_windshield(dt: float, cabin: bool) -> void:
	# Finish the current stroke before parking. Changing speed preserves the phase.
	match _wiper_mode:
		AUTO: _rate = lerpf(0.30, 1.30, _rain)
		SLOW: _rate = 0.65
		FAST: _rate = 1.35
	var advance := _rate * dt
	if _wiper_mode == OFF:
		advance = minf(advance, 1.0 - _phase) if _phase > 0 else 0.0
	if advance > 0:
		_phase = fposmod(_phase + advance, 1.0)
		_travel = minf(1.0, _travel + advance)
		_parked = maxf(0.0, dt - advance / _rate)
	elif _wiper_mode == OFF:
		_parked = minf(2.0, _parked + dt)
		if _parked >= 2.0:
			_travel = 0.0
	# Keep the motor in time in chase views, without drawing through the cabin.
	var pose := _car.get_global_transform_interpolated()
	var visible_glass := cabin or pose.basis.z.dot(_host.camera.global_position - pose.origin) < 0.0
	if _glass:
		_glass.visible = _rain > 0 and visible_glass
	if not visible_glass:
		if _wipers:
			_wipers.hide()
		return
	var wipe := Vector4(_phase, _travel, _parked, 1.0 / _rate)
	if _rain > 0:
		_glass.global_transform = pose
		_glass.material_override.set_shader_parameter("clock", _clock)
		_glass.material_override.set_shader_parameter("wipe", wipe)
	if _wiper_mode == OFF and _phase == 0.0:
		if _wipers:
			_wipers.hide()
		return
	if not _wipers:
		# Two flexible blades and their arms, all in one draw.
		_wipers = _batch(WIPERS,4)
		_wipers.layers = WINDSHIELD_LAYER
		_wipers.multimesh.mesh.subdivide_width = 39
		_wipers.multimesh.mesh.subdivide_depth = 5
		for i in 4:
			_wipers.multimesh.set_instance_custom_data(i, Color(i%2, int(i>=2), 0, 1))
		_wipers.material_override.set_shader_parameter("night", _night)
	_wipers.show()
	_wipers.global_transform = pose
	_wipers.material_override.set_shader_parameter("wipe", wipe)

func _clear() -> void:
	_spray.hide()
	_spray.multimesh.visible_instance_count = 0
	_next = 0
	_last = -1.0
	_emit = 0.0

func _process(dt: float) -> void:
	if not is_instance_valid(_host) or not is_instance_valid(_host.camera):
		if _fall: _fall.hide()
		if _glass: _glass.hide()
		if _wipers: _wipers.hide()
		if _spray: _clear()
		_stop_sound()
		return
	_clock += dt
	var cabin: bool = _host.cabin_view
	if is_instance_valid(_car) and (_rain > 0 or _wiper_mode >= SLOW):
		# The original windshield effect is calibrated for the Sport. In a
		# pedestrian camera it is small and only visible from the front.
		if _host.vehicle_windshield:
			_update_windshield(dt, cabin)
		else:
			if _glass: _glass.hide()
			if _wipers: _wipers.hide()
	if _rain > 0:
		_fall.show()
		_fall.global_position = _host.camera.global_position
		_fall.material_override.set_shader_parameter("clock",_clock)
		var velocity := _car.linear_velocity if cabin and is_instance_valid(_car) else Vector3.ZERO
		_fall.material_override.set_shader_parameter("velocity",velocity)
		var gain: float = _host.road_volume
		if _sound.bus == &"UF Ambience" and DisplayServer.get_name() != "headless":
			if not _sound.stream: _sound.stream = load(SOUND)
			_envelope.update(_sound, _rain*(.16 if cabin else .26), dt)
		elif gain > 0 and DisplayServer.get_name() != "headless":
			_sound.volume_linear = gain*_rain*(0.23 if cabin else 0.37)
			if not _sound.playing:
				if not _sound.stream: _sound.stream = load(SOUND)
				_sound.play()
		else:
			_stop_sound()
	if _wet > 0 and is_instance_valid(_car) and _spray and "wheels" in _car:
		_update_spray(dt)

func _update_spray(dt: float) -> void:
	_emit -= dt
	# Move only the culling box. Already emitted mist stays in world space.
	if _spray.custom_aabb.get_center().distance_squared_to(_car.global_position)>144:
		_spray.custom_aabb = AABB(_car.global_position-Vector3.ONE*44,Vector3.ONE*88)
	if _emit <= 0:
		_emit = maxf(0,_emit + 1.0/[18.0,33.0,60.0][_quality])
		for wheel in _car.wheels:
			if not wheel.grounded or wheel.load_n < 100 or wheel.surface in ["air","ice"]:
				continue
			var n: Vector3 = wheel.normal
			var v: Vector3 = wheel.velocity.slide(n)
			var speed := v.length()
			if speed < 2.0: continue
			if not _spray.visible:
				_spray.show()
			var back := -v/speed
			var side := n.cross(back)
			var point: Vector3 = wheel.contact_point + n*0.08 + back*0.16
			var force := smoothstep(1.6,22.0,speed)
			var splash := smoothstep(0.0,12.0,wheel.depth_mm) if "depth_mm" in wheel else 0.0
			var outward := signf((point-_car.global_position).dot(side))
			var basis_data := Basis(side,n*(0.4+force*(1.0+splash))*_rng.randf_range(0.7,1.3),back*0.65+side*(_rng.randf_range(-0.56,0.56)+outward*splash*1.6))
			var batch := _spray.multimesh
			batch.set_instance_transform(_next,Transform3D(basis_data,point))
			batch.set_instance_custom_data(_next,Color(_clock,sqrt(force)*(1.0+0.65*splash),0,1))
			batch.visible_instance_count = maxi(batch.visible_instance_count,_next+1)
			_next = (_next+1)%batch.instance_count
			_last = _clock
	if _spray.visible:
		if _clock-_last > 0.4:
			_clear()
		else:
			_spray.material_override.set_shader_parameter("clock",_clock)

func _stop_sound() -> void:
	if _sound and _sound.stream:
		_sound.stop()
		_sound.stream = null

func _exit_tree() -> void:
	_stop_sound()
