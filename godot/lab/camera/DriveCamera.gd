extends RefCounted

enum { CLOSE, DISTANT, HOOD, CABIN }
const DRIVER_EYE := Vector3(-0.355, 1.255, 0.46)
var model_scale := Vector3.ONE
const OFFROAD_BONNET := Vector3(0, 2.02, -1.30)
var eye := DRIVER_EYE
var tall := false
const BONNET := Vector3(0, 1.24, -1.15)
const HEAD_LIMIT := Vector3(0.034, 0.022, 0.038)
const HEAD_RATE := Vector3(12.0, 26.0, 12.0)
const ZOOM_LIMIT := [5.0, 4.0, 2.4, 1.6]
const FILTER_STEP := 1.0 / 120.0

var yaw := 0.0
var height := 0.0
var pitch := 0.0
var turn := 0.0
var surge := 0.0
var previous_speed := 0.0
var clearance := 1.0
var sweep := PhysicsShapeQueryParameters3D.new()
var glass: StandardMaterial3D
var tint: Color
var _last_velocity := Vector3.ZERO
var _head := Vector3.ZERO
var _head_speed := Vector3.ZERO
var _acceleration := Vector3.ZERO
var _lean := 0.0
var _mode := -1

func _effective_bonnet() -> Vector3:
	return OFFROAD_BONNET * model_scale if tall else BONNET

func _init() -> void:
	var sphere := SphereShape3D.new()
	sphere.radius = 0.23
	sweep.shape = sphere
	sweep.collision_mask = 1

func bind_glass(shell: MeshInstance3D) -> void:
	if not shell:
		return
	for i in shell.mesh.get_surface_count():
		if shell.mesh.surface_get_material(i).resource_name in ["Sport_Automotive_Glass","HD_M_Clear_automotive_glass"]:
			# VehicleView already duplicates this material for each vehicle.
			glass = shell.get_surface_override_material(i)
			if glass:
				tint = glass.albedo_color
			return

func set_cabin(active: bool) -> void:
	if glass:
		glass.albedo_color = Color(tint, 0.14) if active else tint

func _update_load(basis: Basis, velocity: Vector3, dt: float, reset: bool) -> void:
	var delta_v := velocity - _last_velocity
	_last_velocity = velocity
	if reset:
		_acceleration = Vector3.ZERO
		surge = 0.0
		_lean = 0.0
		_head = Vector3.ZERO
		_head_speed = Vector3.ZERO
		return
	# At 120 FPS the same 60 Hz velocity arrives twice. Filter the impulse
	# before limiting the response, or half the acceleration gets discarded.
	var sample_time := maxf(dt, 1.0 / Engine.physics_ticks_per_second)
	var limit := Vector3(10, 60, 10) * sample_time
	var input := (basis.transposed() * delta_v).clamp(-limit, limit) / dt
	var steps := ceili(dt / FILTER_STEP)
	var step := dt / steps
	var blend := 1.0 - exp(-36.0 * step)
	var ease := 1.0 - exp(-8.0 * step)
	for i in steps:
		_acceleration = _acceleration.lerp(input, blend)
		var load_z := -_acceleration.z / 10.0
		surge = clampf(load_z, -1.0, 1.0)
		_lean = clampf(lerpf(_lean, load_z, ease), -1.0, 1.0)
		if _mode == CABIN:
			_update_head(step)

func _update_head(dt: float) -> void:
	var target := -_acceleration * Vector3(0.0032, 0.0013, 0.0036)
	target.y = clampf(target.y, -HEAD_LIMIT.y, HEAD_LIMIT.y)
	# Exact critically damped spring. Vertical chassis impulses settle faster
	# than the driver's lean, with no synthetic shake on smooth roads.
	var plane := exp(-HEAD_RATE.x * dt)
	var decay := Vector3(plane, exp(-HEAD_RATE.y * dt), plane)
	var offset := _head - target
	var impulse := (_head_speed + HEAD_RATE * offset) * dt
	_head = (target + (offset + impulse) * decay).clamp(-HEAD_LIMIT, HEAD_LIMIT)
	_head_speed = (_head_speed - HEAD_RATE * impulse) * decay

func update(camera: Camera3D, arm: Node3D, pose: Transform3D, velocity: Vector3,
		yaw_rate: float, mode: int, drift: bool, orbit: Vector2, base_fov: float,
		motion: float, dt: float, snap: bool) -> void:
	motion = clampf(motion, 0.0, 1.0)
	snap = snap or mode != _mode or dt <= 0.0 or dt > 0.2
	_mode = mode
	var back := pose.basis.z
	var heading := atan2(back.x, back.z)
	var speed := Vector2(velocity.x, velocity.z).length()
	var blend := 1.0 if snap else 1.0 - exp(-6.0 * dt)
	_update_load(pose.basis, velocity, dt, snap or motion == 0.0)
	var sampled_speed := speed if snap else (previous_speed + speed) * 0.5
	previous_speed = speed
	turn = lerpf(turn, clampf(yaw_rate, -1.2, 1.2) * smoothstep(1.0, 9.0, speed), blend)
	var mounted := mode >= HOOD
	# Speed changes the lens gradually. Throttle and brakes affect posture
	# only, so a gear shift never pumps the field of view.
	var zoom := sampled_speed / sqrt(32.0 * 32.0 + sampled_speed * sampled_speed)
	var fov: float = base_fov + (12.0 if mounted else 0.0) + ZOOM_LIMIT[mode] * zoom * motion
	camera.fov = lerpf(camera.fov, fov, 1.0 if snap or motion == 0.0 else 1.0 - exp(-3.2 * dt))
	var slope := -asin(clampf(back.y, -1.0, 1.0))
	pitch = lerpf(pitch, slope, 1.0 if snap else 1.0 - exp(-10.0 * dt))
	if mode == CABIN:
		var head := _head * motion
		var bank := clampf(atan2(pose.basis.x.y, pose.basis.y.y), -0.15, 0.15)
		arm.global_position = pose * (eye + head)
		arm.rotation = Vector3(pitch - 0.10 - orbit.y + head.z * 0.48 + head.y * 0.30,
			heading + orbit.x + turn * 0.05 * motion, bank * 0.25 * motion - head.x * 0.55)
		return
	if mode == HOOD:
		arm.global_position = pose * _effective_bonnet()
		arm.rotation = Vector3(pitch - 0.10 - orbit.y + _lean * 0.010 * motion,
			heading + orbit.x + turn * 0.05 * motion, 0.0)
		return

	var forward := velocity.dot(-back)
	var slip := angle_difference(heading, atan2(-velocity.x, -velocity.z))
	var slide := clampf(slip, -0.85, 0.85) * smoothstep(0.0, 6.0, forward)
	var target := heading + slide * (0.62 if drift else 0.40) * motion
	yaw = target if snap or motion == 0.0 else lerp_angle(yaw, target, 1.0 - exp(-9.0 * dt))
	var y := pose.origin.y
	height = lerpf(height, y, 1.0 if snap else 1.0 - exp(-13.0 * dt))
	height = clampf(height, y - 0.30, y + 0.30)
	var focus := Vector3(pose.origin.x, height + (1.22 * model_scale.y if tall else 0.62), pose.origin.z)
	var tilt := -0.30 - orbit.y + motion * (clampf(pitch, -0.2, 0.2) * 0.35 + _lean * 0.010)
	var direction := Basis.from_euler(Vector3(tilt, yaw + orbit.x, 0)).z
	var distance := (8.1 if mode == DISTANT else 6.55) + _lean * motion * 0.12
	if tall: distance += 1.65 * model_scale.z
	# Sweep from above the roof so even a wall immediately behind the car cannot
	# push the lens inside the shell. Retract immediately and ease back out.
	sweep.transform = Transform3D(Basis.IDENTITY, pose.origin + Vector3.UP * (3.0 * model_scale.y if tall else 1.90))
	sweep.motion = focus + direction * distance - sweep.transform.origin
	var safe := arm.get_world_3d().direct_space_state.cast_motion(sweep)[0]
	clearance = safe if snap or safe < clearance else lerpf(clearance, safe, blend)
	arm.global_position = sweep.transform.origin + sweep.motion * clearance
	arm.rotation = Vector3(tilt, yaw + orbit.x + turn * 0.064 * motion, 0)

