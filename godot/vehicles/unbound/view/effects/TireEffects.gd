extends Node3D

const TRAIL := preload("res://vehicles/unbound/view/effects/rubber_trail.gdshader")
const PLUME := preload("res://vehicles/unbound/view/effects/plume.gdshader")
const HALF_WIDTH := 0.125
const FULL := 2
# The high bits of the running tread coordinate select the surface in rubber_trail.
const SURFACES := {"dry": 0, "wet": 1, "gravel": 2, "grass": 3}
const TRACK_OPACITY := [0.85, 0.24, 0.56, 0.52]

class Contact:
	var wheel_id := 0
	var point := Vector3.ZERO
	var span := Vector3.ZERO
	var normal := Vector3.UP
	var direction := Vector3.ZERO
	var surface := -1
	var strength := 0.0
	var distance := 0.0
	var next_puff := 0.0
	var slip := 0.0
	var smoke_heat := 0.0
	# Actual dry smoke submitted this physics tick, zero between puffs.
	var smoke_emitted := 0.0

	func stop() -> void:
		surface = -1
		strength = 0.0
		distance = 0.0
		slip = 0.0
		smoke_heat = 0.0
		smoke_emitted = 0.0
		next_puff = 0.0

	func dry_density(dt: float, spin_speed: float, scrub: float, intensity: float) -> float:
		# Marks react immediately. Dense smoke needs sustained sliding under load.
		# Bound the heating rate so one extreme wheel-speed spike cannot saturate it.
		var spin_work := smoothstep(3.0, 8.0, spin_speed)
		var lateral_work := smoothstep(3.2, 6.5, scrub)
		var demand := maxf(spin_work, lateral_work) * intensity
		var rate := 1.25 if demand > smoke_heat else 3.5
		smoke_heat = move_toward(smoke_heat, demand, dt * rate)
		# A hard lock or burnout can give a faint initial wisp.
		var wisp := 0.035 * spin_work * smoothstep(0.0, 0.06, smoke_heat)
		return demand * (wisp + (1.0 - wisp) * smoothstep(0.16, 1.0, smoke_heat))

class Batch extends MultiMeshInstance3D:
	var next := 0
	var last := -INF
	var lifetime: float
	var material := ShaderMaterial.new()

	func _init(shader: Shader, capacity: int, duration: float) -> void:
		lifetime = duration
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		material.shader = shader
		var quad := QuadMesh.new()
		quad.material = material
		multimesh = MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_custom_data = true
		multimesh.mesh = quad
		multimesh.instance_count = capacity
		custom_aabb = AABB(Vector3(-2048.0, -32.0, -2048.0), Vector3(4096.0, 64.0, 4096.0))
		clear()

	func clear() -> void:
		next = 0
		last = -INF
		multimesh.visible_instance_count = 0
		hide()

	func push(pose: Transform3D, data: Color, now: float) -> void:
		last = now
		multimesh.set_instance_transform(next, pose)
		multimesh.set_instance_custom_data(next, data)
		if multimesh.visible_instance_count <= next:
			multimesh.visible_instance_count = next + 1
		next = (next + 1) % multimesh.instance_count

	func tick(now: float) -> void:
		if now - last >= lifetime:
			if visible: clear()
			return
		if not visible: show()
		material.set_shader_parameter("clock", now)

var _car: RigidBody3D
var _level := FULL
var _mobile := OS.has_feature("mobile") or RenderingServer.get_current_rendering_method() == "mobile"
var _time := 0.0
var _contacts: Array[Contact] = []
var _trails: Batch
var _plumes: Batch
var _random := RandomNumberGenerator.new()
var _noise: ImageTexture3D
var _sun: DirectionalLight3D
var _environment: Environment
var _wet := false

func bind_vehicle(car: RigidBody3D) -> void:
	_car = car
	clear_tracks()
	if _plumes: _sync_plume_profile()
	set_physics_process(_level > 0 and is_instance_valid(car))

func clear_tracks() -> void:
	set_process(false)
	_contacts.clear()
	_time = 0.0
	if _trails: _trails.clear()
	if _plumes: _plumes.clear()

func set_quality(level: int) -> void:
	level = clampi(level, 0, FULL)
	if level == _level: return
	_level = level
	clear_tracks()
	if _trails:
		_trails.queue_free()
		_trails = null
	if _plumes:
		_plumes.queue_free()
		_plumes = null
	set_physics_process(level > 0 and is_instance_valid(_car))

func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	set_process(false)
	_sun = get_node_or_null("../Sun") as DirectionalLight3D
	var world := get_node_or_null("../World") as WorldEnvironment
	if world: _environment = world.environment
	set_physics_process(_level > 0 and is_instance_valid(_car))

# Called by Settings after applying the selected effects quality, at startup
# and while the settings sheet is open. Godot sees the real meshes/materials
# even while hidden. No instances are visible and the simulation clock is
# untouched until an actual slip submits the first trail or puff.
func prewarm_selected() -> void:
	if not is_inside_tree() or _level == 0: return
	if not _trails: _create_trails()
	if _level == FULL and not _plumes: _create_plumes()

func _create_trails() -> void:
	var capacity := (1024 if _mobile else 2048) if _level == FULL else (512 if _mobile else 768)
	_trails = Batch.new(TRAIL, capacity, 12.0 if _level == FULL else 8.0)
	_trails.material.set_shader_parameter("lifetime", _trails.lifetime)
	_trails.material.set_shader_parameter("capacity", capacity)
	add_child(_trails)

func _create_plumes() -> void:
	_plumes = Batch.new(PLUME, 64 if _mobile else 96, 0.96)
	_prepare_volume()
	add_child(_plumes)

func _sync_plume_profile() -> void:
	_plumes.material.set_shader_parameter("tall", "offroad" in get_parent() and get_parent().offroad)
	_plumes.material.set_shader_parameter("compact", "hatch" in get_parent() and get_parent().hatch)

func _prepare_volume() -> void:
	# One small periodic density field shared by all puffs and quality switches.
	if not _noise:
		var noise := FastNoiseLite.new()
		noise.frequency = 0.122
		noise.fractal_octaves = 3
		var slices := noise.get_seamless_image_3d(32, 32, 32, false, 0.25)
		_noise = ImageTexture3D.new()
		_noise.create(Image.FORMAT_L8, 32, 32, 32, false, slices)
	_plumes.material.set_shader_parameter("turbulence", _noise)
	_plumes.material.set_shader_parameter("economy", _mobile)
	_sync_plume_profile()
	_plumes.material.render_priority = 2

func _process(_dt: float) -> void:
	# Match rendering interpolation, including during rapid yaw in a drift.
	if not _plumes or not is_instance_valid(_car) or not _car.is_inside_tree():
		return
	var pose := _car.get_global_transform_interpolated()
	var mat := _plumes.material
	mat.set_shader_parameter("world_to_car", pose.affine_inverse())
	mat.set_shader_parameter("car_flow", pose.basis.inverse() * _car.linear_velocity)
	mat.set_shader_parameter("yaw_rate", pose.basis.y.dot(_car.angular_velocity))
	var brake: bool = "braking" in _car and _car.braking
	var lamps: bool = "headlights" in get_parent() and get_parent().headlights
	var reversing: bool = "gear" in _car and _car.gear < 0
	var glow := Vector3(1.0, 0.045, 0.012) * (1.0 if brake else (0.46 if lamps else 0.0))
	if reversing:
		glow += Vector3(0.52, 0.56, 0.64)
	mat.set_shader_parameter("rear_light", glow)
	if is_instance_valid(_sun):
		var direct := _sun.light_color.srgb_to_linear() * _sun.light_energy
		mat.set_shader_parameter("sun_rgb", Vector3(direct.r, direct.g, direct.b))
		mat.set_shader_parameter("sun_dir", _sun.global_basis.z)
	if _environment:
		var sky := _environment.ambient_light_color.srgb_to_linear() * _environment.ambient_light_energy
		mat.set_shader_parameter("sky_rgb", Vector3(sky.r, sky.g, sky.b))

func _physics_process(dt: float) -> void:
	if _level == 0: return
	if not is_instance_valid(_car):
		bind_vehicle(null)
		return
	var wheels: Array = _car.wheels
	# reset_vehicle rebuilds wheels even when the new pose equals the old one.
	if wheels.size() != _contacts.size() or (not wheels.is_empty() and wheels[0].get_instance_id() != _contacts[0].wheel_id):
		clear_tracks()
		for wheel in wheels:
			var contact := Contact.new()
			contact.wheel_id = wheel.get_instance_id()
			_contacts.append(contact)
	_time += dt
	_wet = "road_wetness" in _car and _car.road_wetness > 0.0
	for i in wheels.size():
		_sample(wheels[i], _contacts[i], dt)
	if _trails:
		_trails.tick(_time)
		if _trails.visible:
			var full := _trails.multimesh.visible_instance_count == _trails.multimesh.instance_count
			_trails.material.set_shader_parameter("oldest", _trails.next if full else -1)
	if _plumes:
		if _wet:
			if _plumes.visible: _plumes.clear()
		else:
			_plumes.tick(_time)
		set_process(_plumes.visible)

func _sample(wheel: RefCounted, c: Contact, dt: float) -> void:
	c.smoke_emitted = 0.0
	var surface: int = SURFACES.get(wheel.surface, -1)
	if not wheel.grounded or wheel.load_n <= 100.0 or surface < 0:
		c.stop()
		return
	var point: Vector3 = wheel.contact_point
	var normal: Vector3 = wheel.normal
	var velocity: Vector3 = wheel.velocity.slide(normal)
	var speed := velocity.length()
	var direction := velocity.normalized()
	var delta := point - c.point
	var length := delta.length()
	var step := (0.22 if _mobile else 0.12) if _level == FULL else (0.42 if _mobile else 0.27)
	var id := wheel.get_instance_id()
	if c.wheel_id != id or c.surface != surface or length > step + speed * dt * 1.8 \
			or c.normal.dot(normal) < 0.94 or absf(delta.dot(normal)) > 0.065 \
			or (speed >= 0.18 and (direction.dot(c.direction) < 0.55 or delta.dot(direction) < length * 0.5)):
		c.stop()
		c.wheel_id = id

	# Undo Wheel.tire's low-speed denominator. A stationary burnout can still
	# throw smoke, but only actual tangential travel deposits a ribbon.
	var slip_speed: float = wheel.slip * maxf(2.5, absf(wheel.longitudinal))
	var lateral := absf(wheel.lateral)
	var spin := smoothstep(0.115, 0.36, absf(wheel.slip)) * smoothstep(0.85, 4.0, absf(slip_speed))
	var drift := smoothstep(0.105, 0.32, absf(wheel.slip_angle)) * smoothstep(0.95, 4.0, lateral)
	var load_factor := smoothstep(100.0, 2850.0, wheel.load_n)
	var slip := spin + drift * (1.0 - spin)
	# Brief ABS / torque dips must not cut a row of holes in a continuous skid.
	c.slip = maxf(slip, c.slip - dt * 7.5)
	var intensity := c.slip * load_factor
	var loose := surface >= 2
	var rolling := smoothstep(1.0, 16.0, speed) * load_factor if loose else 0.0
	if _level == FULL and not _wet and surface != 1 and wheel.road_wetness <= 0.0:
		var density: float
		if loose:
			density = smoothstep(0.18, 0.94, intensity)
			density = maxf(density, rolling * (0.72 if surface == 2 else 0.38))
		else:
			var scrub: float = maxf(0.0, -wheel.force.y * wheel.lateral) / wheel.load_n
			density = c.dry_density(dt, absf(slip_speed), scrub, intensity)
		if density > 0.025 and _time >= c.next_puff:
			if not loose:
				c.smoke_emitted = density
			var patch: Vector3 = wheel.right * wheel.lateral - wheel.forward * slip_speed
			_emit(c, point, normal, velocity, patch, surface, density)
	else:
		c.smoke_heat = 0.0

	var strength: float = maxf(intensity, rolling * 0.42) * TRACK_OPACITY[surface]
	if strength < 0.01 or speed < 0.18:
		c.direction = direction
		c.surface = surface
		c.span = Vector3.ZERO
		c.point = point
		c.normal = normal
		c.strength = 0.0
		c.distance = 0.0
		return
	var width := HALF_WIDTH * lerpf(0.77, 1.0, load_factor)
	var span := direction.cross(normal).normalized() * width
	if c.surface == surface and not c.span.is_zero_approx():
		if length < step:
			return
		if not _trails: _create_trails()
		var start := c.point + c.normal * 0.006
		var motion := point + normal * 0.006 - start
		_trails.push(Transform3D(Basis(c.span, span, motion), start),
			Color(c.strength, strength, _time, surface * 32.0 + c.distance), _time)
		c.distance = fmod(c.distance + motion.length(), 32.0)
		c.strength = strength
	c.point = point
	c.surface = surface
	c.normal = normal
	c.direction = direction
	c.span = span

func _emit(c: Contact, point: Vector3, normal: Vector3, velocity: Vector3,
		patch: Vector3, surface: int, density: float) -> void:
	if not _plumes: _create_plumes()
	var speed := velocity.length()
	var interval := lerpf(0.115, 0.046, maxf(density, smoothstep(4.0, 28.0, speed)))
	interval = maxf(interval, 0.063 if _mobile else 0.046)
	c.next_puff = _time + interval
	var back := -velocity.normalized()
	var side := normal.cross(back)
	var drift := patch.limit_length(12.0) * 0.075 + back * minf(speed * 0.028, 0.75)
	drift += side * _random.randf_range(-0.4, 0.4)
	var origin := point + normal * 0.052 + back * 0.02
	var size := _random.randf_range(0.82, 1.25)
	var stretch := back * minf(speed * interval, 2.8)
	_plumes.push(Transform3D(Basis(drift, normal, stretch), origin),
		Color(_time, surface, density, size), _time)
