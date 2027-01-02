extends Node3D

const FALL := preload("res://lab/weather/rain/fall.gdshader")
const FALL_LIT := preload("res://lab/weather/rain/fall_lit.gdshader")
const GLASS := preload("res://lab/weather/rain/glass.gdshader")
const WIPERS := preload("res://lab/weather/rain/wipers.gdshader")
const SPRAY := preload("res://lab/weather/rain/spray.gdshader")
const SOUND := "res://lab/weather/rain/rain.res"
const DROP_COUNTS := [640, 1120, 1640]
const WINDSHIELD_LAYER := 1 << 18
enum { AUTO, OFF, SLOW, FAST }

var _cover: Texture2D
var _lab: Node
var _car: RigidBody3D
var _fall: MultiMeshInstance3D
var _glass: MultiMeshInstance3D
var _wipers: MultiMeshInstance3D
var _spray: MultiMeshInstance3D
var _sound: AudioStreamPlayer
var _envelope := preload("res://game/audio_fx/RainEnvelope.gd").new()
var _prepared_sound: AudioStream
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

# Worker owns numeric data only. Scene nodes and GPU uploads stay on the main thread.
class DropBuffer:
	var buffer: PackedFloat32Array
	var start_state: int
	var end_state: int

	func build(seed_value: int, count: int) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		start_state = rng.state
		buffer = make_buffer(rng, count)
		end_state = rng.state

	static func make_buffer(rng: RandomNumberGenerator, count: int) -> PackedFloat32Array:
		# 3 rows of affine transform followed by INSTANCE_CUSTOM. Keep the RNG
		# sequence identical and submit one buffer instead of 2 calls per drop.
		var buffer := PackedFloat32Array()
		buffer.resize(count * 16)
		for offset in range(0, buffer.size(), 16):
			buffer[offset] = 1.0
			buffer[offset + 5] = 1.0
			buffer[offset + 10] = 1.0
			buffer[offset + 12] = rng.randf()
			buffer[offset + 13] = rng.randf()
			buffer[offset + 14] = rng.randf()
			buffer[offset + 15] = rng.randf()
		return buffer

const FALL_COUNT := 6800
var _drop_job: DropBuffer
var _task := -1

func _join_drops() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

func set_city_cover(texture: Texture2D) -> void:
	if _cover == texture:
		return
	_cover = texture
	if _fall:
		_sync_fall()
	if _spray:
		_spray.material_override.set_shader_parameter("plume",_cover != null)

func _sync_fall() -> void:
	var lit := _cover != null and _quality > 0 and RenderingServer.get_current_rendering_method() == "forward_plus"
	var mat := _fall.material_override as ShaderMaterial
	var target := FALL_LIT if lit else FALL
	if mat.shader != target:
		mat.shader = target
	mat.set_shader_parameter("roofs",_cover)
	mat.set_shader_parameter("strength",(0.34 if _night else 0.58)*sqrt(_rain))
	if lit:
		mat.set_shader_parameter("night_weight",float(_night))

func bind(lab: Node) -> void:
	_join_drops()
	_drop_job = null
	_lab = lab
	_car = lab.car
	_rng.seed = 23948
	if not _fall and "city" in lab and RenderingServer.get_current_rendering_method() == "forward_plus" and OS.get_processor_count() > 2:
		_drop_job = DropBuffer.new()
		_task = WorkerThreadPool.add_task(_drop_job.build.bind(_rng.seed, FALL_COUNT), false, "City rain buffer")
	top_level = true
	global_transform = Transform3D.IDENTITY
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	set_process(false)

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
	if _drop_job and shader == FALL:
		_join_drops()
		# A wet-only preset can seed spray before rain. Never skip or
		# reorder random numbers if a different batch consumed them first.
		if _rng.state == _drop_job.start_state:
			node.multimesh.buffer = _drop_job.buffer
			_rng.state = _drop_job.end_state
		else:
			node.multimesh.buffer = DropBuffer.make_buffer(_rng, count)
		_drop_job = null
	else:
		node.multimesh.buffer = DropBuffer.make_buffer(_rng, count)
	node.hide()
	add_child(node)
	return node

# Allocate hidden batches after the district has supplied its roof map.
# Do not advance the weather, start audio or expose drops in the dry scene.
func prepare_effects() -> void:
	_prepare_drops()
	# Stage the lit variant and audio asset at city load. Keep the player
	# detached from the stream until the first audible frame.
	_sync_fall()
	if not _prepared_sound and _lab.menu.state.get("road_volume", 7) > 0:
		_prepared_sound = load(SOUND)
	_prepare_spray()
	_prepare_wipers()

func _prepare_drops() -> void:
	if not _fall:
		_fall = _batch(FALL,FALL_COUNT)
		_fall.material_override.set_shader_parameter("roofs",_cover)
		_glass = _batch(GLASS,DROP_COUNTS.back())
		_glass.layers = WINDSHIELD_LAYER
		_glass.material_override.render_priority = 100
		_sound = AudioStreamPlayer.new()
		add_child(_sound)

func _prepare_spray() -> void:
	if not _spray:
		_spray = _batch(SPRAY,192 if _cover else 112)
		_spray.material_override.set_shader_parameter("plume",_cover != null)
		_spray.custom_aabb = AABB(_car.global_position-Vector3.ONE*44,Vector3.ONE*88)
		_spray.multimesh.visible_instance_count = 0

func _prepare_wipers() -> void:
	if not _wipers:
		# Two flexible blades and their arms, all in one draw.
		# The four records are fully overwritten below. Preparing blades
		# early must not shift the random sequence for tire spray.
		var state := _rng.state
		_wipers = _batch(WIPERS,4)
		_rng.state = state
		_wipers.layers = WINDSHIELD_LAYER
		_wipers.multimesh.mesh.subdivide_width = 39
		_wipers.multimesh.mesh.subdivide_depth = 5
		for i in 4:
			_wipers.multimesh.set_instance_custom_data(i, Color(i%2, int(i>=2), 0, 1))
		_wipers.material_override.set_shader_parameter("night", _night)

func apply_weather(night: bool, rain: float, wet: float, quality: int) -> void:
	_night = night
	_rain = clampf(rain,0,1)
	_quality = clampi(quality,0,2)
	if _rain > 0:
		_prepare_drops()
		_fall.multimesh.visible_instance_count = ceili([2100,4200,6800][_quality]*sqrt(_rain))
		_glass.multimesh.visible_instance_count = ceili(DROP_COUNTS[_quality]*sqrt(_rain))
		_sync_fall()
		_glass.material_override.set_shader_parameter("strength",(0.81 if night else 0.97)*pow(_rain,0.22))
		_fall.show()
	elif _fall:
		_fall.hide()
		_glass.hide()
		if _sound.bus == &"UF Ambience":
			_envelope.release(_sound)
		else:
			_sound.stop()
			_sound.stream = null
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
	if _wet > 0:
		_prepare_spray()
		_spray.material_override.set_shader_parameter("strength",(0.16 if _night else 0.33)*_wet)
	elif _spray:
		_clear()

func set_wiper_mode(mode: int) -> void:
	_wiper_mode = clampi(mode, AUTO, FAST)
	_update_processing()

func _update_processing() -> void:
	var active := _rain > 0 or _wiper_mode >= SLOW
	if not active:
		_phase = 0.0
		_travel = 0.0
		_parked = 0.0
		if _wipers:
			_wipers.hide()
	set_process(active or _wet > 0)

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
	var visible_glass := cabin or pose.basis.z.dot(_lab.camera.global_position - pose.origin) < 0.0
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
		var forward_speed: float = -_car.linear_velocity.dot(_car.global_basis.z)
		_glass.material_override.set_shader_parameter("airflow", smoothstep(5.0, 32.0, forward_speed))
		_glass.material_override.set_shader_parameter("wipe", wipe)
	if _wiper_mode == OFF and _phase == 0.0:
		if _wipers:
			_wipers.hide()
		return
	_prepare_wipers()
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
	if not is_instance_valid(_car):
		_wiper_mode = AUTO
		apply_weather(false,0,0,0)
		return
	_clock += dt
	var cabin := false
	if _rain > 0 or _wiper_mode >= SLOW:
		cabin = _lab.camera_mode == _lab.rig.CABIN
		_update_windshield(dt, cabin)
	if _rain > 0:
		# Rain follows the active gameplay camera. The car camera is inactive on
		# foot, so keeping the emitter there leaves the player outside the fall box.
		var active_camera := get_viewport().get_camera_3d()
		if not is_instance_valid(active_camera): active_camera = _lab.camera
		_fall.global_position = active_camera.global_position
		_fall.material_override.set_shader_parameter("clock",_clock)
		_fall.material_override.set_shader_parameter("velocity",_car.linear_velocity)
		var gain := float(_lab.menu.state.get("road_volume",7))*.1
		if _sound.bus == &"UF Ambience":
			if not _sound.stream: _sound.stream = _prepared_sound if _prepared_sound else load(SOUND)
			_envelope.update(_sound, _rain*(.16 if cabin else .26), dt)
		elif gain > 0:
			_sound.volume_linear = gain*_rain*(0.23 if cabin else 0.37)
			if not _sound.playing:
				if not _sound.stream:
					_sound.stream = _prepared_sound if _prepared_sound else load(SOUND)
				_sound.play()
		elif _sound.playing:
			_sound.stop()
	if _wet > 0 and "wheels" in _car:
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
			batch.set_instance_custom_data(_next,Color(_clock,sqrt(force)*(1.0+0.65*splash),force,splash))
			if batch.visible_instance_count < _next + 1:
				batch.visible_instance_count = _next + 1
			_next = (_next+1)%batch.instance_count
			_last = _clock
	if _spray.visible:
		if _clock-_last > (0.78 if _cover else 0.4):
			_clear()
		else:
			_spray.material_override.set_shader_parameter("clock",_clock)

func _exit_tree() -> void:
	_join_drops()
	_drop_job = null
	_prepared_sound = null
	if _sound:
		_sound.stop()
		_sound.stream = null
