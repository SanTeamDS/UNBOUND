extends RigidBody3D

signal gear_changed(gear: int)

const Wheel := preload("Wheel.gd")
const VehicleSpec := preload("VehicleSpec.gd")
const DriverAuthority := preload("DriverAuthority.gd")
const NormalCornerBudget := preload("NormalCornerBudget.gd")
const AutomaticShift := preload("AutomaticShift.gd")
const AxleAllocator := preload("AxleAllocator.gd")
const DrivingAssistStack := preload("DrivingAssistStack.gd")
@export var spec: VehicleSpec
# Per-instance setup. Wheel rebuilds must retain the selected cold pressures.
var axle_grip := Vector2.ONE
var cold_pressure := PackedFloat64Array()
var power_scale := 1.0
var rack_scale := 1.0
@export_flags_3d_physics var road_mask := 1
@export var abs_enabled := true
@export var tcs_enabled := true
@export var stability_enabled := true
var wheels: Array[Wheel] = []
var road_wetness := 0.0
var water_map: RefCounted
var steer := 0.0
var throttle := 0.0
var _direction_change_allowed := true
var brake := 0.0
var handbrake := 0.0
var gear := 1
var manual := false
var engine_running := true
var starter := 0.0
var hydro := 0.0
const START_TIME := 0.72
var rpm := 900.0
var steering := 0.0
var shift_time := 0.0
var braking := false
var traction_control := false
var stability := 0.0
var _yaw_error := 0.0
var esc_torque_cut := 0.0
# Axle torque after each limiter, before clutch/drag and wheel brakes.
var torque_trace := Vector4.ZERO
var acceleration := Vector3.ZERO
var previous_velocity := Vector3.ZERO
var pending_reset: Variant = null
var drive := 0.0
var engine_demand := 0.0
var _shift_torque := 0.0
var _clutch_fill := 1.0
var _clutch_contact := 1.0
var _clutch_duration := 0.12
var _overlap_time := 0.0
var _brake_stand := false
var _front_drive := 0.0
var _coast_engagement := 0.0
var service := 0.0
var brake_system := preload("BrakeSystem.gd").new()
const Links := preload("SuspensionLinks.gd")
const BodyLoad := preload("BodyLoad.gd")
const BodyInertia := preload("BodyInertia.gd")
const BodyDamping := preload("BodyDamping.gd")
var loaded_front_share := 0.5
var payload_kg := 0.0
var drive_mode := 0
var assist_choices := {}
## Runtime strength for each driver aid.  A value of zero means disabled,
## 0.5 is the gentle intervention and 1.0 is the full intervention.  Keeping
## this separate from the boolean flags lets the physics use a continuous
## amount while old integrations can still query *_enabled.
var assist_strength := {}
var counter_enabled := true
# Script-level switch for deterministic A/B of Normal driver priority.
var normal_driver_authority_enabled := true
# Narrow Normal corner budget; switch retained for reproducible A/B tests.
var experimental_normal_corner_budget := true
var _normal_corner_gain := 0.0
var normal_speed_relief_enabled := true
# Paired QA runs can select the previous Normal calibration per vehicle.
var normal_corner_revision := true
var normal_axle_revision := true
var normal_overrun_revision := true
var _normal_speed_gain := 0.0
var speed_enabled := true
@export_range(0.0, 1.0) var ackermann := 1.0
var steering_limit := 0.0
const SteeringGrip := preload("SteeringGrip.gd")
var steering_grip := SteeringGrip.new()
var steering_rack := preload("SteeringRack.gd").new()
var drift_control := preload("DriftControl.gd").new()
var drift_enabled := false
const DRIFT_RETURN_S := 0.15
const DRIFT_UNWIND_S := 0.4
var _manual_handbrake := false
var _release_time := DRIFT_UNWIND_S
var _assist_mix := 1.0
var parking_enabled := true
var shift_enabled := false
var _slide_hold := 0.0
var _rear_slide := 0.0
var _slide_split := 0.0
var start_enabled := false
var split_enabled := false
var correction := 0.0
# Actual applied contribution (not the pre-envelope slewed state).
var counter_applied := 0.0
const RoadModes := preload("RoadModes.gd")
const TrackModes := preload("TrackModes.gd")
var mode_profile: Dictionary = RoadModes.profile(0)

func set_road_wetness(amount: float) -> void:
	road_wetness = clampf(amount, 0.0, 1.0)
	for wheel in wheels:
		wheel.road_wetness = road_wetness

func set_drive_mode(index: int) -> void:
	var next_mode := clampi(index, 0, 3)
	if next_mode != drive_mode:
		steering_grip.reset()
		steering_rack.reset()
		drift_control.reset()
		_release_time = DRIFT_UNWIND_S
		_assist_mix = 1.0
		correction = 0.0
		counter_applied = 0.0
	drive_mode = next_mode
	mode_profile = TrackModes.profile(drive_mode) if drive_mode in [1, 2] else RoadModes.profile(drive_mode)
	_apply_assists()

func set_assists(settings: Dictionary) -> void:
	assist_choices.clear()
	for key in settings:
		if str(key).begins_with("aid_"):
			assist_choices[key] = settings[key]
	_apply_assists()

func get_assist_strength(key: String) -> float:
	return float(assist_strength.get(key, 1.0))

func _aid(key: String, default_on: bool) -> bool:
	var choice: int = assist_choices.get("aid_" + key, 0)
	var amount: bool = default_on if choice == 0 else choice >= 2
	# Keep this table available to the tire, brake and stability solvers.  The
	# current boolean paths preserve handling for legacy presets.
	# Choice 2 was the historical “Вкл.” value, so it remains full strength
	# for existing settings files. Choice 3 adds the new gentle intervention.
	assist_strength[key] = 0.0 if not amount else (0.5 if choice == 3 else 1.0)
	return amount

static func assist_defaults(mode: int) -> Dictionary:
	return {
		"abs": true, "tcs": mode != 2, "esc": mode != 2,
		"counter": mode != 2, "speed": true, "drift": mode == 0 or mode == 2,
		"parking": mode != 2, "shift": mode != 3,
		"start": mode in [0, 3], "split": mode == 0,
	}

func _apply_assists() -> void:
	_normal_corner_gain = 0.0
	_normal_speed_gain = 0.0
	var defaults := assist_defaults(drive_mode)
	abs_enabled = _aid("abs", defaults.abs)
	tcs_enabled = _aid("tcs", defaults.tcs)
	stability_enabled = _aid("esc", defaults.esc)
	counter_enabled = _aid("counter", defaults.counter)
	speed_enabled = _aid("speed", defaults.speed)
	if not speed_enabled:
		steering_grip.reset()
		steering_rack.reset()
	drift_enabled = _aid("drift", defaults.drift)
	parking_enabled = _aid("parking", defaults.parking)
	# Auto and Off leave the lever to the driver. Gentle and Full opt in.
	_manual_handbrake = drive_mode == 2 and not parking_enabled
	shift_enabled = _aid("shift", defaults.shift)
	start_enabled = _aid("start", defaults.start)
	split_enabled = _aid("split", defaults.split)
	if not shift_enabled:
		_slide_hold = 0.0
	if not split_enabled:
		_slide_split = 0.0
	if not drift_enabled:
		_rear_slide = 0.0
		drift_control.reset()
	if not counter_enabled:
		correction = 0.0
		counter_applied = 0.0
	if not stability_enabled:
		stability = 0.0
		esc_torque_cut = 0.0
	if not tcs_enabled:
		traction_control = false

func _ready() -> void:
	spec = spec.duplicate()
	spec.read_geometry()

	# Preserve road speed per engine revolution across different model sizes.
	spec.final_drive *= spec.rear_radius / 0.34
	spec.brake_torque *= spec.rear_radius / 0.4317
	if spec.offroad:
		var dimensions := spec.model_scale
		var lower := BoxShape3D.new()
		lower.size = Vector3(2.16,1.01,4.56) * dimensions
		$Chassis.shape = lower
		$Chassis.position = Vector3(0,1.12,-0.09) * dimensions
		var upper := BoxShape3D.new()
		upper.size = Vector3(1.97,0.92,3.04) * dimensions
		$Cabin.shape = upper
		$Cabin.position = Vector3(0,2.09,0.55) * dimensions
		# The roof fittings are two rails with a narrow front crossbar.
		# Keep the middle open above the painted roof.
		_add_roof_box("Roof", Vector3(1.236, 0.038, 2.008), Vector3(0, 2.569, 0.847))
		_add_roof_box("RackLeft", Vector3(0.19, 0.107, 1.94), Vector3(-0.61, 2.6415, 0.82))
		_add_roof_box("RackRight", Vector3(0.19, 0.107, 1.94), Vector3(0.61, 2.6415, 0.82))
		_add_roof_box("RackFront", Vector3(1.15, 0.101, 0.178), Vector3(0, 2.6865, -0.225))
		var spare := CollisionShape3D.new()
		var tire_shape := CylinderShape3D.new()
		tire_shape.radius = 0.54 * dimensions.y
		tire_shape.height = 0.38 * dimensions.z
		spare.shape = tire_shape
		spare.rotation.x = PI/2
		spare.position = Vector3(0.106,1.35,2.43) * dimensions
		add_child(spare)
	elif spec.hatch:
		var chassis := BoxShape3D.new()
		chassis.size = Vector3(1.91,0.68,3.83)
		$Chassis.shape = chassis
		$Chassis.position = Vector3(0,0.55,-0.0685)
		var cabin := BoxShape3D.new()
		cabin.size = Vector3(1.48,0.77,2.10)
		$Cabin.shape = cabin
		$Cabin.position = Vector3(0,1.245,0.4)
	_apply_assists()
	set_payload(0, 0)
	cold_pressure = PackedFloat64Array([spec.pressure_kpa / 100.0, spec.pressure_kpa / 100.0])
	_build_wheels()

func _add_roof_box(label: String, size: Vector3, center: Vector3) -> void:
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size * spec.model_scale
	collider.name = label
	collider.shape = box
	collider.position = center * spec.model_scale
	add_child(collider)

# Body coordinates remain fixed. The original springs settle under
# the added weight, so do not shift the body down by the nominal sag.
func set_payload(passengers: int, cargo_kg: float) -> void:
	var distribution := BodyLoad.calculate(spec, passengers, cargo_kg)
	mass = distribution.mass_kg
	center_of_mass = distribution.center
	loaded_front_share = distribution.front_share
	payload_kg = distribution.payload_kg
	inertia = BodyInertia.calculate(spec, payload_kg, distribution.payload_offset) + distribution.payload_inertia

func _build_wheels() -> void:
	_front_drive = spec.front_drive
	wheels.clear()
	var nodes := [$WheelFL, $WheelFR, $WheelRL, $WheelRR]
	for i in 4:
		var track := spec.front_track if i < 2 else spec.rear_track
		var radius := spec.front_radius if i < 2 else spec.rear_radius
		var center := Vector3(track * (i % 2 - 0.5), radius, spec.wheelbase * (-0.5 if i < 2 else 0.5))
		wheels.append(Wheel.new(nodes[i], center, get_rid(), road_mask))
		wheels[i].road_wetness = road_wetness
		wheels[i].tire_kind = 2 if spec.offroad else (1 if spec.front_drive == 1 else 0)
		wheels[i].reference_n = spec.mass_kg * 9.81 * (spec.front_share if i < 2 else 1.0 - spec.front_share) * 0.5
		wheels[i].condition.cold_bar = cold_pressure[0 if i < 2 else 1]
		wheels[i].condition.reset()

func set_command(p_steer: float, p_throttle: float, p_brake: float, p_handbrake: float, allow_direction_change := true) -> void:
	_direction_change_allowed = allow_direction_change
	steer = clampf(p_steer, -1, 1)
	var gas := clampf(p_throttle, 0, 1)
	var pedal := clampf(p_brake, 0, 1)
	handbrake = clampf(p_handbrake, 0, 1)
	if gas < 0.65 or pedal < 0.75 or handbrake >= 0.1:
		_overlap_time = 0.0
		_brake_stand = false
	# A held brake must never turn a stop into reverse.
	if allow_direction_change and not manual and engine_running and linear_velocity.slide(global_basis.y).length() < 0.25 and handbrake < 0.1:
		if gear > 0 and pedal > 0.08 and brake <= 0.08 and gas <= 0.08:
			_shift(-1)
		elif gear < 0 and gas > 0.08 and pedal <= 0.08:
			_shift(1)
	throttle = gas
	brake = pedal
	var auto_reverse := not manual and gear < 0
	service = throttle if auto_reverse else brake
	drive = brake if auto_reverse else throttle
	if service > 0.05 and not _brake_stand:
		drive = 0.0
	braking = service > 0.02 or handbrake > 0.02

func toggle_engine() -> bool:
	if linear_velocity.length() > 0.5 or throttle > 0.05 or brake > 0.05 and gear < 0 and not manual:
		return false
	if engine_running or starter > 0:
		engine_running = false
		starter = 0.0
		_shift(0)
	else:
		starter = START_TIME
	engine_demand = 0.0
	_shift_torque = 0.0
	_coast_engagement = 0.0
	shift_time = 0.0
	return true

func set_manual(value: bool) -> void:
	if value == manual:
		return
	manual = value
	if not manual and gear == 0 and engine_running:
		var speed := -linear_velocity.dot(global_basis.z)
		var next := -1 if speed < -0.5 else 1
		while next > 0 and next+1 < spec.ratios.size() and _predicted_rpm(next) > spec.redline-300:
			next += 1
		_shift(next)
	set_command(0,0,0,0)

func _center_split(slide := 0.0) -> float:
	var nominal := spec.front_drive
	if nominal <= 0.0 or nominal >= 1.0:
		return nominal
	# Shift torque rearward progressively in AWD drift. Axle unloading
	# and split-surface grip still override this request below.
	if split_enabled:
		nominal *= 1.0 - 0.75 * slide
	# Keep the calibrated split through ordinary pitch and roll. Couple
	# according to available tire torque on different surfaces or at lift.
	var front := (wheels[0].limit_n + wheels[1].limit_n) * spec.front_radius
	var rear := (wheels[2].limit_n + wheels[3].limit_n) * spec.rear_radius
	if front + rear <= 0.0:
		# No road reaction to redistribute. Reweighting the two freely
		# spinning axles would change indicated shaft speed without work.
		return _front_drive
	var grip_share := front / (front + rear)
	var unload := 1.0 - smoothstep(0.0, 0.20, minf(front, rear) / (front + rear))
	var contrast := absf(_surface_grip(0) - _surface_grip(2))
	return lerpf(nominal, grip_share, maxf(unload, smoothstep(0.0, 0.35, contrast)))

func _surface_grip(first: int) -> float:
	var left := wheels[first]
	var right := wheels[first + 1]
	return 0.5 * (left.profile.x * (1.0 - 0.92 * left.hydro) + right.profile.x * (1.0 - 0.92 * right.hydro))

func _shaft_speed() -> float:
	return lerpf(wheels[2].omega+wheels[3].omega,wheels[0].omega+wheels[1].omega,_front_drive)*0.5

func _predicted_rpm(next: int) -> float:
	var rolling := absf(linear_velocity.dot(global_basis.z)) / spec.rear_radius
	var shaft := absf(_shaft_speed())
	return maxf(rolling,shaft) * spec.final_drive * spec.ratios[maxi(next,0)] * 60.0 / TAU

func shift_manual(step: int) -> bool:
	if not manual or not engine_running or absi(step) != 1:
		return false
	var next := gear + step
	if next < -1 or next >= spec.ratios.size():
		return false
	var speed := -linear_velocity.dot(global_basis.z)
	if next < 0 and speed > 1.5:
		return false
	if next != 0 and next * speed >= 0.0 and _predicted_rpm(next) > spec.redline:
		return false
	# Successive taps retarget one clutch cycle, without stacking delays.
	var remaining := shift_time
	_shift(next)
	if next != 0:
		shift_time = minf(remaining if remaining > 0.0 else spec.shift_duration, 0.095)
		_shift_torque = 0.0
	return true

func _shift(next: int) -> void:
	if next != gear:
		_clutch_fill = 0.0 if next > gear and gear > 0 else 1.0
		shift_time = spec.shift_duration if next > 0 and gear > 0 else 0.0
		_shift_torque = 0.0
		if shift_time > 0.0:
			for wheel in wheels:
				_shift_torque += wheel.axle_torque_nm
		gear = next
		gear_changed.emit(gear)

func reset_vehicle(pose: Transform3D) -> void:
	_clutch_contact = 1.0
	_overlap_time = 0.0
	_brake_stand = false
	_normal_corner_gain = 0.0
	_normal_speed_gain = 0.0
	_release_time = DRIFT_UNWIND_S
	_assist_mix = 1.0
	pending_reset = pose
	_clutch_fill = 1.0
	drift_control.reset()
	_rear_slide = 0.0
	_slide_hold = 0.0
	_slide_split = 0.0
	global_transform = pose
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	previous_velocity = Vector3.ZERO
	acceleration = Vector3.ZERO
	_shift(1 if engine_running else 0)
	hydro = 0.0
	shift_time = 0
	engine_demand = 0.0
	_shift_torque = 0.0
	_coast_engagement = 0.0
	brake_system.reset()
	rpm = 900 if engine_running else 0
	steering = 0
	steering_limit = 0
	steering_grip.reset()
	steering_rack.reset()
	correction = 0
	counter_applied = 0.0
	stability = 0
	esc_torque_cut = 0.0
	traction_control = false
	set_command(0, 0, 0, 0)
	_build_wheels()
	reset_physics_interpolation()

func _speed_kmh(local_v: Vector3) -> float:
	return Vector2(local_v.x, local_v.z).length() * 3.6

# The HUD owns this buffer. Diagnostic snapshots remain independent.
func write_dashboard(data: Dictionary) -> void:
	data.speed_kmh = _speed_kmh(global_basis.inverse() * linear_velocity)
	data.gear = gear
	data.rpm = rpm
	data.braking = braking
	data.manual = manual
	data.engine_running = engine_running
	data.starter = starter
	data.hydro = hydro

func get_telemetry() -> Dictionary:
	var local_v := global_basis.inverse() * linear_velocity
	var reports: Array[Dictionary] = []
	for wheel in wheels:
		reports.append(wheel.report())
	return {"speed_kmh": _speed_kmh(local_v),
		"manual": manual, "engine_running": engine_running, "starter": starter, "hydro": hydro,
		"gear": gear, "rpm": rpm, "braking": braking, "wheels": reports,
		"acceleration": acceleration, "tcs": traction_control, "esc": absf(stability) > 0.01 or esc_torque_cut > 0.01,
		"slip_angle": atan2(local_v.x, maxf(0.1, absf(local_v.z)))}

func _update_brake_stand(dt: float) -> void:
	# Require a deliberate pedal overlap at rest. Keep normal braking on the road.
	var eligible := engine_running and (gear == 1 or (gear < 0 and not manual)) \
			and throttle >= 0.65 and brake >= 0.75 and handbrake < 0.1 \
			and linear_velocity.length() < (1.5 if _brake_stand else 0.45)
	_overlap_time = _overlap_time + dt if eligible else 0.0
	_brake_stand = _overlap_time >= 0.25
	if _brake_stand:
		if gear < 0:
			_shift(1)
		service = brake
		drive = throttle
	elif service > 0.05:
		drive = 0.0

func _powertrain(dt: float, speed: float, beta: float) -> float:
	# A rotating chassis loses forward projection before it loses momentum.
	# Only use planar speed for slide envelopes, never for shaft RPM or reverse.
	var travel := speed
	if drive_mode == 2 and speed > 0.0:
		travel = Vector2(speed, linear_velocity.dot(global_basis.x)).length()
	# Don't cut front pull abruptly as the rear crosses neutral on a transition.
	if drive_mode == 2 and drift_enabled and spec.front_drive > 0.0 and speed > 3.0 and wheels[2].grounded and wheels[3].grounded:
		var rear_angle := absf(wheels[2].slip_angle + wheels[3].slip_angle) * 0.5
		_rear_slide = maxf(smoothstep(0.13, 0.25, rear_angle), _rear_slide - dt)
	else:
		_rear_slide = 0.0
	esc_torque_cut = 0.0
	torque_trace = Vector4.ZERO
	# Keep the gearbox settled during the short neutral phase of a transition.
	var sliding := travel > 6.0 and (absf(beta) > 0.14 or (drive_mode == 1 and absf(steering) > 0.065))
	_slide_hold = 0.18 if sliding and shift_enabled else maxf(0.0, _slide_hold - dt)
	var demand := smoothstep(0.08, 0.28, absf(beta)) * smoothstep(5, 12, speed)
	if split_enabled and speed > 0.0:
		_slide_split = maxf(demand, _slide_split - dt * 3.8)
	else:
		_slide_split = 0.0
	_front_drive = _center_split(_slide_split)
	if _brake_stand and spec.front_drive < 1.0:
		# Open the AWD front coupling while the front brakes hold the car.
		_front_drive = 0.0
	if not engine_running or gear == 0:
		_clutch_contact = 1.0
		traction_control = false
		_coast_engagement = 0.0
		engine_demand = 0.0
		if starter > 0.0:
			starter = maxf(0.0,starter-dt)
			var progress := 1.0-starter/START_TIME
			rpm = 260*smoothstep(0,0.2,progress) + 850*smoothstep(0.56,0.9,progress)
			if starter == 0:
				engine_running = true
				if not manual:
					_shift(1)
		else:
			var free_rpm := lerpf(900,spec.redline,throttle) if engine_running else 0.0
			rpm = move_toward(rpm,free_rpm,dt*(8200 if rpm < free_rpm else 4400))
		return 0.0
	var axle := _shaft_speed()
	# Body speed stops representing shaft speed when the driven tires
	# leave the road. Keep the ratio until they can transmit force again.
	var supported := (_front_drive > 0.0 and wheels[0].load_n + wheels[1].load_n > 0.0) \
			or (_front_drive < 1.0 and wheels[2].load_n + wheels[3].load_n > 0.0)
	var output := absf(axle) * spec.final_drive * 60 / TAU
	# Don't kick down as the car rotates and the longitudinal projection
	# of velocity falls in a drift. Release the hold as speed dies away.
	var hold_gear := shift_enabled and _slide_hold > 0.0 and travel > 6.0
	if supported and not manual and gear > 0 and shift_time == 0 and not hold_gear:
		var next := AutomaticShift.requested_gear(spec, mode_profile, drive_mode, gear, drive, speed, output)
		if next > gear or (next < gear and _predicted_rpm(next) < spec.redline - 300.0):
			_shift(next)
	# Manual shifts start between ticks, automatic shifts here. Advance
	# both clutch ramps on the same clock, including the first tick.
	shift_time = maxf(0, shift_time - dt)
	var ratio := spec.ratios[maxi(gear, 0)]
	var request := drive
	if drive_mode == 3 and spec.front_drive == 0.0 and gear > 0:
		request = RoadModes.pedal(request)
	if handbrake <= 0.2 and drive_mode == 2 and drift_enabled and spec.front_drive == 0.0 and gear > 0 \
			and speed > 0.0 and wheels[2].grounded and wheels[3].grounded:
		var spin := maxf(wheels[2].slip, wheels[3].slip)
		request = drift_control.pedal(request, spin, beta, travel, road_wetness,
				drift_control.recovery_gain(beta, get_assist_strength("drift")) * _assist_mix)
	var response := float(mode_profile.throttle_rate)
	engine_demand = move_toward(engine_demand, request, dt * (response if request > engine_demand else 9.0))
	if not supported:
		engine_demand = minf(engine_demand, request)
	var inertia := maxf(spec.crank_inertia, 0.05)
	traction_control = false
	if handbrake > 0.2:
		var engine_nm := spec.torque(rpm) * power_scale * engine_demand
		_clutch_contact = 0.0
		_coast_engagement = 0.0
		var drag_nm := spec.coast_torque * lerpf(0.35, 1.0, rpm / spec.redline)
		var free_nm := engine_nm * (1.0 - smoothstep(0.92, 1.0, rpm / spec.redline)) - drag_nm
		rpm = clampf(rpm + free_nm * dt / inertia * 60.0 / TAU, 900.0, spec.redline)
		return 0.0
	var torque := _clutch_torque(dt, output, ratio, inertia, supported)
	torque = _limit_drive_torque(torque, dt, output, ratio, speed)
	torque = _assist_torque(torque, speed, travel, beta, supported)
	var drag := _engine_braking(dt, axle, ratio, supported)
	var output_torque := (torque - drag) * signi(gear)
	if shift_time <= 0.0:
		return output_torque
	# Release the old clutch before applying torque through the next ratio.
	# Never carry positive drive into a brake request.
	var ramp := minf(spec.shift_ramp, 0.5 * spec.shift_duration)
	var outgoing := 1.0 - smoothstep(0.0, ramp, spec.shift_duration - shift_time)
	var incoming := 1.0 - smoothstep(0.0, ramp, shift_time)
	var previous := clampf(_shift_torque, minf(0, output_torque), maxf(0, output_torque))
	return previous * outgoing + output_torque * incoming

func _clutch_torque(dt: float, output: float, ratio: float, inertia: float, supported: bool) -> float:
	var floor_rpm := 900 + 2200 * engine_demand if gear <= 1 else 900.0
	var target_rpm := minf(spec.redline, maxf(floor_rpm, output * ratio))
	var transfer_nm := 0.0
	if _clutch_contact < 1.0:
		# A rolling driven axle needs less synchronization than a locked one.
		if _clutch_contact == 0.0:
			var mismatch := absf(rpm - output * ratio) / spec.redline
			_clutch_duration = lerpf(0.12, 0.24, smoothstep(0.05, 0.55, mismatch))
			# With the pedal down the launch clutch can already be at its bite
			# point. Blend back to a rolling engagement as road speed builds.
			if gear == 1 and supported and service <= 0.05:
				var preload_gain := smoothstep(0.2, 0.85, engine_demand) * smoothstep(1500, 3500, rpm)
				var road_speed := linear_velocity.slide(global_basis.y).length()
				var rolling := smoothstep(0.0, 3.0, road_speed)
				_clutch_contact = 0.58 * preload_gain * (1.0 - rolling)
				var takeup := lerpf(0.66, 0.16, rolling) * (1.0 - smoothstep(9.0, 15.0, road_speed))
				_clutch_duration *= 1.0 - preload_gain * takeup
		_clutch_contact = move_toward(_clutch_contact, 1.0, dt / _clutch_duration)
		# Transfer only angular momentum actually lost by the flywheel.
		var drop := maxf(0.0, rpm - target_rpm)
		transfer_nm = minf(drop * TAU / 60.0 * inertia / dt, spec.torque(rpm) * 0.35) * _clutch_contact * drive
		rpm -= transfer_nm / inertia * dt * 60.0 / TAU
	if _clutch_contact >= 1.0 or rpm < target_rpm or drive <= 0.05:
		rpm = move_toward(rpm, target_rpm, dt * 22000)
	var pressure := _clutch_contact * _clutch_contact
	var torque := (spec.torque(rpm) * power_scale * engine_demand * pressure + transfer_nm) * ratio * spec.final_drive * spec.efficiency
	if manual and gear > 1:
		# Anti-stall clutch slips below idle. Tall gears cannot launch like first.
		torque *= lerpf(1.0 / gear, 1.0, smoothstep(0,1300,output*ratio))
	return torque

func _limit_drive_torque(torque: float, dt: float, output: float, ratio: float, speed: float) -> float:
	# Rev limiting must use axle speed even while the tachometer catches up.
	var headroom := (spec.redline - output * ratio) * TAU / (60.0 * ratio * spec.final_drive)
	var last_torque := 0.0
	for i in 4:
		if (_front_drive if i < 2 else 1.0-_front_drive) > 0:
			last_torque += wheels[i].force.x * wheels[i].rest.y * signi(gear)
	var resistance := maxf(0.0, last_torque)
	torque = minf(torque, maxf(0.0, resistance + (2.0 * spec.wheel_inertia + _reflected_inertia()) * headroom / dt))
	if gear < 0:
		torque *= 1.0 - smoothstep(spec.reverse_kmh - 4.0, spec.reverse_kmh, -speed * 3.6)
	if service > 0.05 and not _brake_stand:
		torque = 0.0
	# After an upshift the pressure plate takes time to carry full torque.
	# Rate is independent of wheelspin, steer, and electronic interventions.
	if _clutch_fill < 1.0 and shift_time < spec.shift_ramp:
		_clutch_fill = minf(1.0, _clutch_fill + dt / (spec.shift_duration + spec.shift_ramp))
		if spec.front_drive == 0.0:
			var full_load := spec.torque(rpm) * power_scale * ratio * spec.final_drive * spec.efficiency
			torque = minf(torque, full_load * _clutch_fill)
	return torque

func _assist_torque(torque: float, speed: float, travel: float, beta: float, supported: bool) -> float:
	torque_trace.x = torque
	var brake_loss := 0.0
	if start_enabled and torque > 0 and not _brake_stand:
		# A developing slide must not release extra launch torque.
		var engagement := smoothstep(15, 24, absf(speed))
		var launch_limit := mass * lerpf(5.15, 6.65, smoothstep(0, 1.8, absf(speed))) * spec.rear_radius
		if tcs_enabled:
			# One traction budget. Avoid imposing the straight-line clutch
			# calibration on an AWD axle with additional available grip.
			brake_loss = _launch_brake_loss(speed, launch_limit)
			launch_limit = maxf(launch_limit, _axle_capacity() * 0.98) + brake_loss
		elif spec.front_drive == 0.0:
			# Feed the launch clutch in progressively on a steered RWD start.
			# No wheel speed feedback or individual braking with TCS off.
			var turn := smoothstep(0.0, 0.48, absf(steering))
			var lateral := speed * speed * absf(tan(steering)) / spec.wheelbase
			var corner := smoothstep(4.0, 9.0, lateral)
			launch_limit *= (1.0 - 0.27 * turn) * (1.0 - 0.30 * road_wetness) * (1.0 - 0.44 * corner)
		torque = lerpf(minf(torque, launch_limit), torque, engagement)
	torque_trace.y = torque
	# ESC can unload the driven axle during a developing sideslip even with
	# traction control off. Wheelspin alone never requests this correction.
	if stability_enabled and speed > 4.0 and handbrake < 0.1 and supported and torque > 0:
		# The centre of mass travels sideways even in a tight, rolling turn.
		# At low speed require rear slip to distinguish a spin from parking.
		var rear_slip := absf(wheels[2].slip_angle + wheels[3].slip_angle) * 0.5
		var threshold := float(mode_profile.esc_threshold)
		if drive_mode == 1 and spec.front_drive == 0.0:
			threshold = lerpf(threshold, 0.18, smoothstep(0.1, 0.85, road_wetness))
		esc_torque_cut = DrivingAssistStack.esc_cut(beta, rear_slip, speed,
				threshold, get_assist_strength("esc") * _assist_mix)
		if gear > 0 and drive_mode != 2 and tcs_enabled and esc_torque_cut > 0.0:
			esc_torque_cut = DrivingAssistStack.corner_cut(esc_torque_cut, beta, rear_slip,
					_yaw_error, wheels[2], wheels[3])
		torque *= 1.0 - esc_torque_cut
	torque_trace.z = torque
	if drive_mode == 2 and drift_enabled and torque > 0 and speed > 0 and _front_drive == 0.0:
		if gear > 0 and wheels[2].grounded and wheels[3].grounded:
			var lateral := absf(wheels[2].slip_angle + wheels[3].slip_angle) * 0.5
			var rear_capacity := (wheels[2].limit_n + wheels[3].limit_n) * spec.rear_radius
			torque = drift_control.rear_torque(torque, rear_capacity, lateral, travel, drive,
					get_assist_strength("drift") * _assist_mix, beta)
	elif drive_mode == 2 and drift_enabled and torque > 0 and speed > 0:
		# Reserve lateral force at driven front tires during turn-in.
		var turn := smoothstep(0.25, 0.85, absf(steer)) * smoothstep(3.0, 7.0, speed) * (1.0 - smoothstep(12.0, 17.0, speed))
		var front_limit := (wheels[0].limit_n + wheels[1].limit_n) * spec.front_radius
		# Reserve front grip on entry. Allow more pull only once the rear is sliding.
		var budget := lerpf(0.64, 0.34, _front_drive)
		budget = lerpf(budget, 0.85, _rear_slide * (1.0 - smoothstep(7.0, 11.0, speed)))
		var cap := front_limit * budget / _front_drive if _front_drive > 0 else torque
		if _front_drive < 1 and steer * beta < 0:
			var rear_limit := (wheels[2].limit_n + wheels[3].limit_n) * spec.rear_radius
			var slide_weight := smoothstep(0.05, 0.21, absf(beta)) * smoothstep(7.0, 10.0, speed)
			cap = lerpf(cap, minf(cap, 0.35 * rear_limit / (1.0 - _front_drive)), slide_weight)
		# Front drive has no independent steering axle. Keep its lateral
		# reserve even with gentle self-alignment.
		var reserve_gain := drift_control.recovery_gain(beta, get_assist_strength("drift"))
		if spec.front_drive == 1.0:
			reserve_gain = maxf(reserve_gain, 0.98)
		# A hard ceiling made half and full throttle indistinguishable.
		# Keep some pedal travel available even on a saturated front axle.
		var pedal_share := drive * (2.0 - drive)
		torque = lerpf(torque, minf(torque, cap * pedal_share), turn * reserve_gain * _assist_mix)
	if tcs_enabled and torque > 0 and not _brake_stand:
		var capacity := _axle_capacity() + brake_loss * (1.0 - esc_torque_cut)
		# On split surfaces, trade some acceleration for less yaw. Use
		# surface friction here so ordinary roll doesn't cut the throttle.
		var split := lerpf(absf(wheels[2].profile.x-wheels[3].profile.x),absf(wheels[0].profile.x-wheels[1].profile.x),_front_drive)
		var split_cut := 0.26 if spec.front_drive == 0.0 else 0.29
		capacity *= 1.0 - (split_cut if drive_mode == 0 else 0.10) * smoothstep(0.25, 0.85, split)
		# Reduce only the soft profile's excess torque on wet roads.
		var strength := get_assist_strength("tcs") * _assist_mix
		if (drive_mode == 3 or (drive_mode == 1 and spec.front_drive == 0.0)) and strength > 0.0:
			strength = lerpf(strength, 1.0, 0.4 * smoothstep(0.1, 0.85, road_wetness))
		var limited := DrivingAssistStack.tcs_torque(torque, capacity, strength)
		traction_control = limited < torque
		torque = limited
	torque_trace.w = torque
	return torque

func _engine_braking(dt: float, axle: float, ratio: float, supported: bool) -> float:
	# A gradual take-up avoids a step in axle torque on lift. Let go
	# immediately on throttle, below idle or when rolling against the gear.
	var clutch_rpm := axle * signi(gear) * spec.final_drive * ratio * 60.0 / TAU
	var target := smoothstep(1000.0, 1800.0, clutch_rpm) * (1.0 - smoothstep(0, 0.15, engine_demand))
	_coast_engagement = minf(target, _coast_engagement + dt / spec.coast_engagement)
	var normalized := clampf(clutch_rpm / spec.redline, 0.0, 1.0)
	var drag := spec.coast_torque * normalized * ratio * spec.final_drive * _coast_engagement
	if not supported:
		# Overrun still dissipates wheel energy without a tire contact.
		# Bound the impulse by the inertia of the driven pair.
		return minf(drag, 2.0 * spec.wheel_inertia * absf(axle) / dt)
	# ABS can only release hydraulic pressure. On low grip the clutch
	# must also limit overrun torque to keep the rear wheels rolling.
	var grip := _axle_capacity(true)
	var coast_limit := grip * spec.coast_grip_share
	# On overrun, limit clutch torque by the remaining combined-slip budget.
	# Leave straight-line engine braking and unsupported wheel drag intact.
	if normal_overrun_revision and gear == 1 and _normal_street_tires() and grip > 0.0:
		var reserve := 0.0
		for i in [2, 3]:
			var wheel := wheels[i]
			if not wheel.grounded or wheel.surface != "dry":
				return minf(drag, coast_limit)
			var usage := absf(wheel.force.y) / maxf(wheel.limit_n, 1.0)
			reserve += wheel.limit_n * wheel.rest.y * sqrt(maxf(0.0, 1.0 - usage * usage))
		var loaded := 1.0 - smoothstep(0.55, 0.95, reserve / grip)
		coast_limit = lerpf(coast_limit, minf(coast_limit, reserve * 0.25), loaded)
	return minf(drag, coast_limit)

# The axle limiter budgets net tire torque. During a tight launch, the
# inside TCS brake absorbs part of the engine torque before it reaches the
# ground. Account only for asymmetric braking, never common wheelspin.
func _launch_brake_loss(speed: float, limit: float) -> float:
	if drive_mode != 3 or gear != 1 or speed <= 0.0 or speed >= 10.0 or shift_time > 0.0 \
			or not _normal_street_tires() or not stability_enabled or not experimental_normal_corner_budget \
			or get_assist_strength("tcs") < 0.99 or get_assist_strength("esc") < 0.99 \
			or steer * steering <= 0.0 or handbrake > 0.0 or service > 0.0:
		return 0.0
	for wheel in wheels:
		if not wheel.grounded or wheel.surface != "dry" or wheel.load_n <= 0.0:
			return 0.0
	var inside := wheels[3] if steering > 0.0 else wheels[2]
	var outside := wheels[2] if steering > 0.0 else wheels[3]
	var loss := maxf(0.0, inside.tcs_brake_nm - outside.tcs_brake_nm)
	# Bound last tick's feedback independently of brake demand. Fade out
	# through first-gear corner exit and yield to spin control at its onset.
	var gain := smoothstep(0.1, 0.5, absf(steer)) * (1.0 - smoothstep(4.0, 10.0, speed))
	gain *= 1.0 - smoothstep(0.12, float(mode_profile.tcs_onset), maxf(inside.slip, outside.slip))
	return minf(loss, limit * 0.15) * gain

func _axle_capacity(coasting := false) -> float:
	var total := INF
	for i in [0,2]:
		var share := _front_drive if i == 0 else 1.0-_front_drive
		if share <= 0.0: continue
		var grip := (wheels[i].limit_n + wheels[i+1].limit_n) * wheels[i].rest.y if coasting else _drive_capacity(wheels[i]) + _drive_capacity(wheels[i+1])
		total = minf(total,grip/share)
	return total

# Full TCS and ESC share the same budget whether inherited or selected.
func _update_normal_corner_budget(dt: float, speed: float, yaw: float, beta: float,
		curvature: float, available: float) -> void:
	if not experimental_normal_corner_budget or drive_mode != 3 or spec.front_drive != 0.0 or spec.hatch or spec.offroad \
			or not tcs_enabled or not stability_enabled or not start_enabled \
			or get_assist_strength("tcs") < 0.99 or get_assist_strength("esc") < 0.99 \
			or road_wetness > 0.001 or speed <= 0.0 or not engine_running or gear != 1 \
			or shift_time > 0.0 or drive < 0.4 or service > 0.05 or handbrake >= 0.1:
		_normal_corner_gain = 0.0
		return
	for wheel in wheels:
		if not wheel.grounded or wheel.load_n <= 0.0 or wheel.limit_n <= 0.0 or wheel.surface != "dry":
			_normal_corner_gain = 0.0
			return
	var yaw_limit := minf(10.0, available / mass) / maxf(1.0, speed)
	var yaw_error := yaw + clampf(speed * curvature, -yaw_limit, yaw_limit)
	var rear_alpha := maxf(absf(wheels[2].slip_angle), absf(wheels[3].slip_angle))
	var target := NormalCornerBudget.gain(speed, drive, steer * steering, beta, yaw_error, rear_alpha)
	# Yield immediately to the existing current-step ESC proposal. This only
	# gates the relief; never rescales or suppresses ESC itself.
	if speed > 4.0:
		var onset := float(mode_profile.esc_threshold) * 0.24
		var rear_mean_alpha := absf(wheels[2].slip_angle + wheels[3].slip_angle) * 0.5
		var moving := maxf(smoothstep(7.0, 11.0, speed), smoothstep(0.13, 0.22, rear_mean_alpha))
		var esc_proposal := 0.96 * smoothstep(onset, onset + 0.08, absf(beta)) * moving * get_assist_strength("esc")
		target *= 1.0 - smoothstep(0.10, 0.45, esc_proposal)
	_normal_corner_gain = NormalCornerBudget.advance(_normal_corner_gain, target, dt)

func _drive_capacity(wheel: Wheel) -> float:
	var gain := _normal_corner_gain if gear == 1 and shift_time <= 0.0 else 0.0
	# Front-driven cars can spend part of the torque reserve on exit.
	# Leave rear-drive stability and the tire solver's force limit intact.
	if spec.front_drive > 0.0 and drive_mode in [1, 3] and gear > 0 and steering * steer > 0 \
			and shift_time <= 0.0 and service == 0.0 and handbrake == 0.0 and wheel.grounded and wheel.hydro < 0.1:
		var rolling := smoothstep(8.0, 12.0, wheel.longitudinal) * (1.0 - smoothstep(20.0, 27.0, wheel.longitudinal))
		var grip := 1.0 - smoothstep(0.06, 0.14, absf(wheel.slip))
		gain = maxf(gain, 0.28 * rolling * grip * smoothstep(0.3, 0.95, absf(steer)) * smoothstep(0.4, 0.9, drive))
	return DrivingAssistStack.wheel_budget(wheel, gear, drive_mode == 0, mode_profile.tcs_onset, gain, drive_mode != 2)

# The steering curve follows steering settings, not the source of the
# selection or the driver's choice of traction/stability aids.
func _normal_auto_steering() -> bool:
	return normal_speed_relief_enabled and drive_mode == 3 and speed_enabled and _normal_street_tires()

func _normal_speed_relief(dt: float, speed: float, beta: float, enabled: bool) -> float:
	if not enabled or speed <= 70.0 / 3.6 or speed >= (175.0 if normal_corner_revision else 100.0) / 3.6 or absf(steer) <= 0.2:
		_normal_speed_gain = 0.0
		return 0.0
	for wheel in wheels:
		if not wheel.grounded or wheel.limit_n <= 0.0 or wheel.surface != "dry":
			_normal_speed_gain = 0.0
			return 0.0
	var left := wheels[0]
	var right := wheels[1]
	var use := (left.force.length() + right.force.length()) / maxf(1.0, left.limit_n + right.limit_n)
	var worst := maxf(left.force.length() / left.limit_n, right.force.length() / right.limit_n)
	var alpha := maxf(absf(left.slip_angle), absf(right.slip_angle))
	var fade := smoothstep(90.0 / 3.6, 100.0 / 3.6, speed)
	var throttle_cut := smoothstep(0.35, 0.70, throttle)
	if normal_corner_revision:
		fade = smoothstep(150.0 / 3.6, 175.0 / 3.6, speed)
		throttle_cut *= 1.0 - 0.65 * smoothstep(95.0 / 3.6, 125.0 / 3.6, speed)
	var window := smoothstep(70.0 / 3.6, 80.0 / 3.6, speed) * (1.0 - fade)
	var target := window * (1.0 - smoothstep(0.74, 0.87, use)) * (1.0 - smoothstep(0.88, 0.96, worst)) \
			* (1.0 - smoothstep(0.10, 0.18, alpha)) * (1.0 - smoothstep(0.055, 0.105, absf(beta))) \
			* smoothstep(0.2, 0.8, absf(steer)) * (1.0 - throttle_cut)
	# Slow entry, immediate release if actual grip is used.
	_normal_speed_gain = minf(target, _normal_speed_gain + dt * 4.0)
	return _normal_speed_gain

func _steer(dt: float, speed: float, side_speed: float, yaw: float, beta: float) -> void:
	# One envelope per physics tick for steering, torque and yaw assists.
	var manual_pull := _manual_handbrake and handbrake > 0.0
	if manual_pull:
		_release_time = 0.0
	elif _manual_handbrake:
		_release_time = minf(DRIFT_UNWIND_S, _release_time + dt)
	else:
		_release_time = DRIFT_UNWIND_S
	_assist_mix = smoothstep(0.0, DRIFT_RETURN_S, _release_time)
	var lock := deg_to_rad(spec.steering_deg)
	var max_angle := lock
	var auto_steering := _normal_auto_steering()
	var speed_relief := _normal_speed_relief(dt, speed, beta, auto_steering)
	var auto_corner := auto_steering and normal_corner_revision and normal_axle_revision
	if auto_corner:
		for wheel in wheels:
			if not wheel.grounded or wheel.surface != "dry" or wheel.load_n <= 0.0:
				auto_corner = false
				break
	# Use last tick's front contacts so the grip estimate precedes this
	# steering command, without probing or applying tire forces twice.
	if speed_enabled:
		var falloff: float = mode_profile.falloff
		if drive_mode == 1 and spec.front_drive == 0.0:
			falloff = lerpf(falloff, 0.016, smoothstep(0.1, 0.85, road_wetness))
		elif drive_mode == 0 and spec.front_drive == 0.0:
			falloff *= 1.12
		# Keep fine corrections near centre and the low-grip calibration.
		if drive_mode == 3 and _normal_street_tires() and speed > 16.0:
			var high_speed := smoothstep(16.0, 34.0, speed)
			for wheel in wheels:
				if not wheel.grounded or wheel.surface != "dry":
					high_speed = 0.0
					break
			if high_speed > 0.0:
				falloff *= 1.0 - 0.30 * high_speed * smoothstep(0.10, 0.5, absf(steer))
				# Use the extra front load near full input. Fade the allowance
				# as aero load levels out to avoid scrubbing speed on fast bends.
				var extra_lock := smoothstep(24.0, 29.0, speed) * lerpf(0.16, 0.025, smoothstep(30.0, 37.0, speed))
				falloff *= 1.0 - extra_lock * smoothstep(0.5, 1.0, absf(steer))
				if auto_corner:
					falloff *= SteeringGrip.fast_turn_scale(speed, steer, yaw, wheels[0], wheels[1], engine_demand if not manual else 0.0)
		# Soften the speed curve, not the physical lock. Blending straight
		# to full lock would introduce large steering angles at motorway speed.
		var relief := (1.0 - get_assist_strength("speed")) * (1.0 - smoothstep(19.0, 30.0, absf(speed)))
		falloff *= 1.0 - 0.4 * relief * (1.0 - smoothstep(0.55, 1.0, absf(steer)))
		if drive_mode != 2:
			falloff *= steering_grip.road_boost(dt, speed, steer, beta, wheels[0], wheels[1])
			# Reduce scrub only while both contacts resist the requested turn.
			if steer * yaw < 0.0 and drive_mode in [1, 3] and speed > 0 and wheels[0].grounded and wheels[1].grounded:
				var direction := -signf(steer)
				var slip := minf(direction * wheels[0].slip_angle, direction * wheels[1].slip_angle)
				var onset := lerpf(0.12, 0.10, smoothstep(10.0, 14.0, speed))
				var scrub := smoothstep(onset, onset + 0.12, slip) * smoothstep(0.45, 0.95, absf(steer))
				var trim := maxf(0.85 * road_wetness, 1.15 * drive)
				falloff *= 1.0 + trim * scrub * (1.0 - smoothstep(10.0, 18.0, speed))
		else:
			# Longer wheelbases need more angle for the same drift entry arc.
			falloff *= minf(1.0, pow(2.68 / spec.wheelbase, 2.0))
			var entry := (1.0 - smoothstep(0.05, 0.24, absf(beta))) * (1.0 - smoothstep(14.0, 21.0, speed))
			falloff *= 1.0 - 0.32 * entry * (1.0 - drive)
		falloff *= 1.0 - 0.14 * speed_relief
		# Reduce scrub only after both front contacts build slip in a powered
		# turn. Preserve turn-in, countersteering and deliberate lift-off.
		if normal_corner_revision and _normal_corner_gain > 0.0 and drive > 0.4 and steer * steering > 0.0:
			var front_slip := minf(absf(wheels[0].slip_angle), absf(wheels[1].slip_angle))
			# At low speed the centre of mass moves into a tight turn even
			# without a slide. Use rotation to distinguish it from opposite lock.
			if auto_corner and steer * yaw < 0.0:
				var trim := 0.15 * smoothstep(0.08, 0.16, front_slip) + 0.22 * smoothstep(0.15, 0.19, front_slip)
				falloff *= 1.0 + _normal_corner_gain * trim
			elif not auto_corner and steer * beta <= 0.0:
				falloff *= 1.0 + 0.15 * _normal_corner_gain * smoothstep(0.08, 0.16, front_slip)
		max_angle = steering_grip.update(dt, speed, steer, beta, lock, falloff, wheels[0], wheels[1])
		if drive_mode in [0, 1]:
			max_angle = steering_grip.road_angle(dt, speed, steer, beta, yaw, max_angle,
					drive_mode == 0, wheels, road_wetness)
		var turn_input := 0.0 if handbrake > 0.0 else steer
		max_angle = minf(lock, steering_grip.sustained_angle(dt, speed, turn_input, beta, yaw,
				max_angle, wheels, drive_mode == 2, drive_mode == 0, drive))
	# Retain countersteering authority when the tail steps out at speed.
	var slide := smoothstep(0.04, 0.30, absf(beta)) * smoothstep(3, 10, speed)
	if speed_enabled and beta * steer > 0:
		var counter_lock := minf(lock, absf(beta) + 0.10)
		var authority := slide
		if drive_mode == 2 and drift_enabled:
			authority = maxf(slide, smoothstep(0.28, 0.46, absf(beta)) * smoothstep(3.0, 5.0, speed))
		max_angle = lerpf(max_angle, maxf(max_angle, counter_lock), authority)
	if manual_pull:
		max_angle = lock
	steering_limit = max_angle
	var assist := 0.0
	if counter_enabled:
		assist = DrivingAssistStack.countersteer(beta, yaw, slide,
				mode_profile.countersteer, get_assist_strength("counter"), handbrake)
	var requested_angle := steer * max_angle if speed_enabled else steering_rack.direct(steer, lock)
	if _assist_mix < 1.0 and speed_enabled:
		# Keep the same progressive ratio as the unassisted rack. A tap
		# must never request more travel after the driver drops the lever.
		var direct := steering_rack.direct(steer, lock)
		if not manual_pull and steer * steering > 0.0:
			direct = clampf(direct, -absf(steering), absf(steering))
		requested_angle = lerpf(direct, requested_angle, _assist_mix)
	var priority := (normal_driver_authority_enabled and drive_mode == 3) or drive_mode == 2
	# Once body sideslip builds beyond ordinary cornering, progressively
	# release the Normal-only limit on the selected countersteer aid.
	var priority_input := steer
	if drive_mode == 3:
		priority_input *= 1.0 - smoothstep(0.115, 0.175, absf(beta))
	# Explicit Drift countersteer yields to the driver and handbrake.
	var counter_weight := 1.0
	if drive_mode == 2:
		counter_weight = (1.0 - smoothstep(0.0, 0.8, absf(steer))) * (1.0 - smoothstep(0.0, 0.2, handbrake))
		if manual_pull or speed <= 0.0 or not wheels[0].grounded or not wheels[1].grounded \
				or minf(wheels[0].load_n, wheels[1].load_n) <= 0.0:
			counter_weight = 0.0
	var correction_target := assist
	if priority:
		correction_target = DriverAuthority.protect(correction_target, priority_input, requested_angle)
	correction = move_toward(correction, correction_target, dt * 2.4)
	# After an intentional reversal, the old slewed state can still oppose
	# the driver. Bound the applied correction too, not the physical rack.
	counter_applied = DriverAuthority.protect(correction, priority_input, requested_angle) if priority else correction
	if drive_mode == 2:
		counter_applied *= counter_weight * _assist_mix
		if counter_weight <= 0.0:
			correction = 0.0
	# Caster follows the front contact velocity. Do not stack it with
	# explicit countersteer or override a manual opt-out.
	var unwind_weight := 1.0 - smoothstep(DRIFT_RETURN_S, DRIFT_UNWIND_S, _release_time)
	var align := 0.0
	var front_contact := wheels[0].grounded and wheels[1].grounded
	var auto_catch: bool = (drive_mode == 2 and not manual_pull and counter_enabled
			and gear > 0 and minf(wheels[0].load_n, wheels[1].load_n) > 0.0)
	if drift_enabled and front_contact and (drive_mode != 2 or auto_catch):
		var front_speed := side_speed - yaw * spec.wheelbase * (1.0 - loaded_front_share)
		var strength := get_assist_strength("drift")
		if auto_catch:
			strength = drift_control.recovery_gain(beta, strength)
			var release := drift_control.release_lock(speed, beta, yaw, steer, strength, handbrake, drive, road_wetness)
			requested_angle *= 1.0 - release * _assist_mix
			align = drift_control.slide_align(dt, speed, front_speed, beta, yaw, steer, release,
					slide, spec.front_drive, drive, road_wetness) * strength * _assist_mix
			# During recovery follow a fast outward swing when the driver
			# is already countersteering. Never turn against their input.
			if _release_time < DRIFT_UNWIND_S and beta * steer > 0.0 and yaw * beta > 0.0:
				var catch := unwind_weight * slide
				align += clampf(yaw * 0.17, -0.22, 0.22) * _assist_mix * catch * strength * absf(steer)
			if align * counter_applied > 0.0:
				align = move_toward(align, 0.0, absf(counter_applied))
		else:
			align = drift_control.align(dt, speed, front_speed, beta, steer, slide, spec.front_drive) * strength
	else:
		drift_control.reset()
	var target := clampf(requested_angle + counter_applied + align, -lock, lock)
	if speed_enabled and drive_mode != 2:
		target = steering_rack.update(dt, speed, steering, target, steer, slide, wheels[0], wheels[1])
	var return_gain := lerpf(1.0, steering_rack.return_gain, get_assist_strength("speed"))
	var rate := 2.8 * return_gain if is_zero_approx(steer) else 1.65 + (0.65 * slide if speed_enabled else 0.0)
	# Unwind old lock at the return rate. Keep normal turn-in on the new side.
	if drive_mode in [1, 2, 3] and speed_enabled and steer * steering < 0.0 and target * steering < 0.0:
		var reversal := smoothstep(0.0, 0.45, absf(steer)) * (1.0 - smoothstep(10.0, 15.0, absf(speed)))
		rate = lerpf(rate, 2.8, reversal * get_assist_strength("speed"))
	# Wind on lock sooner in tight turns without speeding up automatic return.
	if drive_mode in [1, 3] and speed_enabled and speed > 0 and steer * target > 0.0 and absf(steering) < absf(target):
		var rolling := smoothstep(1.0, 4.0, speed) * (1.0 - smoothstep(9.0, 16.0, speed))
		rate *= 1.0 + 0.35 * rolling * get_assist_strength("speed")
	# Slow small rack motions at speed but allow fast countersteering.
	var fast := smoothstep(18.0, 40.0, absf(speed))
	var response := lerpf(0.020, 0.085, fast) * smoothstep(12.0, 18.0, absf(speed)) * (1.0 - slide)
	if speed_enabled and response > 0.0 and drive_mode != 2:
		# Keep the small-signal filter. Reduce lag symmetrically for strong
		# commands so the second half of a lane change cannot dominate.
		if drive_mode in [0, 1]:
			response *= 1.0 - 0.42 * smoothstep(0.18, 0.85, absf(steer))
		# Retain the soft centre, but follow a committed turn promptly.
		response *= 1.0 - 0.65 * smoothstep(0.72, 1.0, absf(steer))
		var filtered := lerpf(steering,target,1.0-exp(-dt * return_gain / response))
		target = lerpf(filtered, target, 1.0 - get_assist_strength("speed"))
	if auto_corner and speed < 16.0 and drive > 0.4:
		rate *= SteeringGrip.turn_in_rate(speed, steer, yaw, steering, target, wheels[0], wheels[1])
	# With full travel available the driver needs to be able to unwind
	# lock as quickly as they release or reverse their steering input.
	if _manual_handbrake and _release_time < DRIFT_UNWIND_S and steering * (target - steering) < 0.0 and steer * steering <= 0.0:
		rate = maxf(rate, 4.8)
	if drive_mode == 2 and steer * beta > 0.0 and (target - steering) * steer > 0.0:
		rate = maxf(rate, 4.8 * smoothstep(0.0, 0.4, absf(steer)) * smoothstep(0.06, 0.20, absf(beta)))
	if auto_catch and drift_enabled and _release_time < DRIFT_UNWIND_S and (target - steering) * beta > 0.0:
		rate += 4.0 * _assist_mix * unwind_weight * get_assist_strength("drift") * smoothstep(0.06, 0.22, absf(beta))
	steering = move_toward(steering, target, dt * rate * float(mode_profile.rack_rate) * rack_scale)

func _normal_street_tires() -> bool:
	return _street_compound() and road_wetness <= 0.001

func _street_compound() -> bool:
	return normal_axle_revision and spec.front_drive == 0.0 \
			and not spec.offroad and not spec.hatch

func _suspension(state: PhysicsDirectBodyState3D, curvature: float) -> float:
	# Jolt resolves pitch and roll from the contact forces. The bar only
	# redistributes the measured spring reactions, preserving axle load.
	for i in 4:
		var wheel := wheels[i]
		var share := spec.front_share if i < 2 else 1 - spec.front_share
		# 0 gives parallel wheels, 1 gives the geometric inside/outside split.
		wheel.angle = atan2(tan(steering), 1 - ackermann * curvature * wheel.rest.x) if i < 2 else 0.0
		wheel.probe(state, spec.travel, spec.mass_kg * share / 2, spec.frequency[0 if i < 2 else 1], spec.damping,
			spec.bump_damping_scale, spec.rebound_damping_scale, spec.bump_stop_scale)
	for i in range(0, 4, 2):
		var left := wheels[i]
		var right := wheels[i+1]
		if left.grounded and right.grounded:
			var distribution := spec.front_roll_share if i == 0 else 1.0 - spec.front_roll_share
			# Keep the normal cornering rate, then reduce incremental bar
			# stiffness over large split bumps to let each wheel articulate.
			var split := left.compression - right.compression
			var knee := spec.travel * 0.5
			var flex := signf(split) * maxf(absf(split) - knee, 0.0)
			var bar := (split - flex * 0.75) * spec.anti_roll * 2.0 * distribution
			bar = clampf(bar, -left.load_n, right.load_n)
			left.load_n += bar
			right.load_n -= bar
	Links.pitch_support(wheels, center_of_mass.y, spec.wheelbase, -state.linear_velocity.dot(state.transform.basis.z))
	BodyDamping.apply(wheels, state.transform.basis.inverse() * state.angular_velocity, mass)
	var available := 0.0
	hydro = 0.0
	# All Sport profiles share the dry compound. Fade steering stiffness and
	# load sensitivity together above 72 km/h, independent of assists.
	var street := _normal_street_tires()
	# Keep the same carcass through rain onset. Water changes peak grip
	# via the surface profile and hydro. Preserve the dedicated wet pad.
	# The drift recovery envelope belongs to the aid. With the aid off,
	# changing profiles must preserve the same contact forces mid-shift.
	var drift_recovery := drive_mode == 2 and drift_enabled
	var drift_street := drift_recovery and _street_compound()
	var road_speed := state.linear_velocity.length()
	var response := 1.0 - smoothstep(20.0, 32.0, road_speed)
	# Retain a steeper front falloff on reversals, while the rear supports
	# the extra lateral load when the driver releases the wheel.
	var front_falloff := lerpf(0.083, 0.60, smoothstep(20.0, 30.0, road_speed))
	var rear_falloff := lerpf(0.045, 0.104, response)
	for i in 4:
		var wheel := wheels[i]
		var street_tire := (street and wheel.surface == "dry") or (drift_street and wheel.paved)
		var gain := response if street_tire else 0.0
		wheel.slide_falloff = (front_falloff if i < 2 else rear_falloff) if street_tire else 1.0
		# A wider rear shoulder lets rolling tires recover lateral force
		# progressively. Locked hubs still consume the same friction circle.
		if drift_recovery and wheel.paved:
			if street_tire:
				wheel.slide_falloff = 1.0 if i < 2 else 0.030
			elif i >= 2:
				wheel.slide_falloff = lerpf(1.0, 0.30, road_wetness)
		wheel.cornering_stiffness = lerpf(9.6, 12.2, gain) if i >= 2 else lerpf(8.0, 10.6, gain)
		if street_tire:
			wheel.cornering_stiffness *= 1.0 + (0.13 if i < 2 else 0.21) * (1.0 - response)
		# Cold pressure changes sidewall response independently of heat buildup.
		var nominal_bar := spec.pressure_kpa / 100.0
		wheel.cornering_stiffness *= 1.0 + 0.35 * (wheel.condition.cold_bar - nominal_bar) / nominal_bar
		var depth := 0.0
		if road_wetness > 0 and water_map and wheel.grounded and wheel.paved:
			depth = water_map.depth_mm(wheel.contact_point, road_wetness) * smoothstep(0.94,0.999,wheel.normal.y)
		var angles := Links.geometry(wheel.tire_kind, i < 2, signf(wheel.rest.x), wheel.compression / spec.travel)
		wheel.link_camber = angles.x
		wheel.angle += angles.y
		wheel.forward = wheel.forward.rotated(state.transform.basis.y, -angles.y)
		wheel.camber_rad = angles.x - asin(clampf(wheel.normal.dot(state.transform.basis.x), -1, 1)) if wheel.grounded else 0.0
		wheel.water_contact(state.step, depth, spec.tread_mm * (1.0 - 0.75 * wheel.condition.wear), wheel.condition.pressure_bar * 100.0)
		hydro = maxf(hydro, wheel.hydro)
		var grip := wheel.profile.x * (1.0 - 0.92 * wheel.hydro)
		if street_tire:
			grip *= lerpf(1.03, 1.0, road_wetness)
		var tire_limit := spec.tire_limit(wheel.load_n, grip)
		# Reduce load sensitivity at low speed. An unloaded tire still produces zero force.
		tire_limit = lerpf(tire_limit, spec.grip * grip * wheel.load_n, 0.75 * gain)
		# Normal street compound tolerates sustained heat. Keep tread wear intact.
		wheel.condition.street_compound = street_tire and normal_overrun_revision
		wheel.prepare_contact(state.step, tire_limit * axle_grip[0 if i < 2 else 1], spec.relaxation_length)
		available += wheel.limit_n
	return available

# Return the wheel to brake. Don't request a yaw rate the current surfaces
# can't sustain, particularly when both axles are on wet pavement or ice.
func _stability_wheel(speed: float, yaw: float, curvature: float, available: float) -> int:
	_yaw_error = 0.0
	stability = 0.0
	if not stability_enabled or absf(speed) <= 4.0 or handbrake >= 0.1 or available <= 0.0:
		return -1
	var yaw_limit := minf(10.0, available / mass) / absf(speed)
	var yaw_error := yaw + clampf(speed * curvature, -yaw_limit, yaw_limit)
	var threshold := float(mode_profile.esc_threshold)
	_yaw_error = yaw_error
	stability = DrivingAssistStack.yaw_brake(yaw_error, speed, threshold, get_assist_strength("esc") * _assist_mix)
	if is_zero_approx(stability):
		return -1
	# Outside front for oversteer. Inside rear for understeer, preserving
	# steering authority at the saturated front axle.
	var axle := 0 if yaw_error * yaw > 0.0 else 2
	return axle + int(stability > 0.0)

func _apply_contact(state: PhysicsDirectBodyState3D, wheel: Wheel) -> void:
	var tire := wheel.force
	var stopping := wheel.brake_request_nm
	# Static friction at a locked contact resists gravity even at zero slip.
	if stopping > 0 and absf(wheel.longitudinal) < 0.6 and absf(wheel.omega) < 0.5:
		var share := 0.25 if service > 0 and not _brake_stand else 0.5
		var hold := -mass * share * (state.total_gravity.dot(wheel.forward) + 15 * wheel.longitudinal)
		if _brake_stand:
			# Static friction also opposes thrust from the spinning axle.
			var j := 0 if _front_drive == 1.0 else 2
			for i in [j, j + 1]:
				hold -= share * wheels[i].force.x * wheels[i].forward.dot(wheel.forward)
		var cap := minf(wheel.limit_n, stopping / wheel.rest.y)
		tire.x = lerpf(tire.x, clampf(hold, -cap, cap), 1 - smoothstep(0.1, 0.6, absf(wheel.longitudinal)))
		tire = tire.limit_length(wheel.limit_n)
	wheel.force = tire
	if wheel.load_n > 0:
		var rolling := wheel.load_n * 0.014 * wheel.profile.y * clampf(wheel.longitudinal, -1, 1)
		var tangent := wheel.forward * (tire.x - rolling) + wheel.right * tire.y
		state.apply_force(wheel.normal * wheel.load_n + tangent + wheel.water_drag, wheel.offset)
	wheel.animate(state.step)

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if wheels.is_empty():
		return
	# Jolt can integrate the previous tick's tire forces after a teleport.
	if pending_reset != null:
		state.transform = pending_reset
		state.linear_velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
		pending_reset = null
	var dt := state.step
	var basis_world := state.transform.basis
	var v := state.linear_velocity
	var speed := -v.dot(basis_world.z)
	acceleration = basis_world.inverse() * (v - previous_velocity) / dt
	previous_velocity = v
	var side_speed := v.dot(basis_world.x)
	var yaw := state.angular_velocity.dot(basis_world.y)
	var beta := atan2(side_speed, maxf(1, absf(speed)))
	_steer(dt, speed, side_speed, yaw, beta)
	var curvature := tan(steering) / spec.wheelbase
	var available := _suspension(state, curvature)
	var esc_wheel := _stability_wheel(speed, yaw, curvature, available)
	# Request forward while reversing. Brake on the way out, then take up
	# the clutch at walking speed, without requiring another pedal press.
	if _direction_change_allowed and not manual and engine_running and gear < 0 and throttle > 0.08 and brake <= 0.08 and handbrake < 0.1 and speed >= -1.5:
		_shift(1)
		service = brake
		drive = throttle
		braking = service > 0.02 or handbrake > 0.02
	var opposing := manual and gear != 0 and speed * signi(gear) < -1.5
	if manual:
		service = maxf(brake, throttle) if opposing else brake
		drive = 0.0 if opposing else throttle
		braking = service > 0.02 or handbrake > 0.02
	_update_normal_corner_budget(dt, speed, yaw, beta, curvature, available)
	_update_brake_stand(dt)
	var torque := _powertrain(dt, speed, beta)
	if opposing:
		torque = 0.0
	brake_system.update(dt, service, handbrake, speed, beta, drive_mode, int(parking_enabled))
	var assist_entry := drift_enabled and not _manual_handbrake and drive_mode == 2 and gear > 0 and wheels[2].grounded and wheels[3].grounded
	brake_system.drift_entry(dt, speed, beta, steer, drive, spec.front_drive, get_assist_strength("drift") if assist_entry else 0.0)
	braking = braking or brake_system.parking > 0.02
	var bias := brake_system.bias(spec.front_bias)
	var front := torque * _front_drive
	var rear := torque - front
	var front_diff := AxleAllocator.transfer(spec, wheels, gear, front, dt, 0) if spec.front_drive > 0 else 0.0
	var rear_diff := AxleAllocator.transfer(spec, wheels, gear, rear, dt, 2) if spec.front_drive < 1 else 0.0
	for i in 4:
		var wheel := wheels[i]
		var diff := front_diff if i < 2 else rear_diff
		var motor := (front if i < 2 else rear)*0.5 + (diff if i%2 == 0 else -diff)
		var stopping := brake_system.pressure * spec.brake_torque * (bias if i < 2 else 1.0 - bias)
		if _brake_stand and (i < 2) == (_front_drive == 1.0):
			stopping = 0.0
		if brake_system.parking > 0.0:
			# Handbrake bias is configurable; default 0 keeps the classic rear-only pull.
			var handbrake_front_bias := clampf(float(get_meta("handbrake_front_bias", 0.0)), 0.0, 1.0)
			var handbrake_share := handbrake_front_bias if i < 2 else 1.0 - handbrake_front_bias
			stopping += brake_system.parking * spec.handbrake_torque * handbrake_share
		wheel.diff_nm = diff if i % 2 == 0 else -diff
		wheel.driver_brake_nm = stopping
		wheel.tcs_brake_nm = 0.0
		wheel.esc_brake_nm = absf(stability) * 1150 if i == esc_wheel else 0.0
		if tcs_enabled and not _brake_stand and motor * signi(gear) > 0.0 and torque * signi(gear) > 0.0:
			wheel.tcs_brake_nm = DrivingAssistStack.spin_brake(motor * signi(gear),
					_drive_capacity(wheel), wheel.slip * signi(gear), get_assist_strength("tcs") * _assist_mix)
			if gear > 0 and drive_mode != 2 and wheel.tcs_brake_nm > 0.0:
				wheel.tcs_brake_nm *= DrivingAssistStack.corner_brake(wheel, wheel.slip, mode_profile.tcs_onset)
				# ESC already applies its own brake request on this wheel.
				wheel.tcs_brake_nm = maxf(0.0, wheel.tcs_brake_nm - wheel.esc_brake_nm)
			traction_control = traction_control or wheel.tcs_brake_nm > 0.0
		stopping += wheel.tcs_brake_nm + wheel.esc_brake_nm
		wheel.axle_torque_nm = motor
		wheel.brake_request_nm = stopping
	var reflected := _reflected_inertia()
	for first in range(0, 4, 2):
		var driven := spec.front_drive > 0.0 if first == 0 else spec.front_drive < 1.0
		var capacity := AxleAllocator.lock_capacity(spec, gear, front if first == 0 else rear) if driven else 0.0
		var crank := reflected if first == 2 else 0.0
		var use_abs: bool = abs_enabled and (first == 0 or brake_system.parking < 0.1)
		if (capacity > 0.0 or crank > 0.0) and wheels[first].limit_n > 0.0 and wheels[first+1].limit_n > 0.0:
			AxleAllocator.integrate_pair(wheels[first], wheels[first+1], dt, spec.wheel_inertia,
					crank, use_abs, capacity, spec.differential_type == 1)
			continue
		for i in range(first, first + 2):
			var wheel := wheels[i]
			wheel.force = wheel.tire(dt, wheel.axle_torque_nm, wheel.brake_request_nm,
					spec.wheel_inertia, use_abs)
	for wheel in wheels:
		_apply_contact(state, wheel)
	state.apply_central_force(-v * v.length() * spec.drag)
	# Deploy progressively with forward airflow. Limit the load at high
	# speed to preserve suspension travel. Jolt resolves axle reactions.
	if not spec.offroad and not spec.hatch and speed > 16.0:
		var pressure := minf(speed * speed, 34.0 * 34.0) * smoothstep(16.0, 23.0, speed)
		var centre := center_of_mass + Vector3.BACK * spec.aero_offset
		state.apply_force(-basis_world.y * pressure * spec.downforce, basis_world * centre)

# Flywheel inertia belongs to the RWD powertrain in every drive profile.
# Disengage for wheel braking, launch slip and shifts.
func _reflected_inertia() -> float:
	if _clutch_contact < 1.0:
		return 0.0
	if spec.front_drive != 0.0 or gear <= 0 or not engine_running:
		return 0.0
	if service > 0.0 or handbrake > 0.0:
		return 0.0
	for i in [2,3]:
		if wheels[i].limit_n <= 0.0:
			return 0.0
	var ratio := spec.ratios[gear] * spec.final_drive
	var shaft_rpm := _shaft_speed() * ratio * 60.0 / TAU
	var coupled := smoothstep(1500.0, 3200.0, shaft_rpm)
	coupled *= 1.0 - smoothstep(0.0, spec.shift_ramp, shift_time)
	return spec.crank_inertia * ratio * ratio * coupled
