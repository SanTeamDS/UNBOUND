extends RigidBody3D

signal gear_changed(gear: int)

const Wheel := preload("Wheel.gd")
const VehicleSpec := preload("VehicleSpec.gd")
@export var spec: VehicleSpec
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
var esc_torque_cut := 0.0
var acceleration := Vector3.ZERO
var previous_velocity := Vector3.ZERO
var pending_reset: Variant = null
var drive := 0.0
var engine_demand := 0.0
var _shift_torque := 0.0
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
var speed_enabled := true
@export_range(0.0, 1.0) var ackermann := 1.0
var steering_limit := 0.0
var steering_grip := preload("SteeringGrip.gd").new()
var steering_rack := preload("SteeringRack.gd").new()
var drift_control := preload("DriftControl.gd").new()
var drift_enabled := false
var parking_enabled := true
var shift_enabled := false
var _slide_hold := 0.0
var _slide_split := 0.0
var start_enabled := false
var split_enabled := false
var correction := 0.0
const RoadModes := preload("RoadModes.gd")
const TrackModes := preload("TrackModes.gd")
var mode_profile: Dictionary = RoadModes.profile(0)

func set_road_wetness(amount: float) -> void:
	road_wetness = clampf(amount, 0.0, 1.0)
	for wheel in wheels:
		wheel.road_wetness = road_wetness

func set_drive_mode(index: int) -> void:
	drive_mode = clampi(index, 0, 3)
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
		"counter": mode != 2, "speed": true, "drift": mode == 0,
		"parking": mode != 2, "shift": mode != 3,
		"start": mode in [0, 3], "split": mode == 0,
	}

func _apply_assists() -> void:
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
	shift_enabled = _aid("shift", defaults.shift)
	start_enabled = _aid("start", defaults.start)
	split_enabled = _aid("split", defaults.split)
	if not shift_enabled:
		_slide_hold = 0.0
	if not split_enabled:
		_slide_split = 0.0
	if not drift_enabled:
		drift_control.reset()
	if not counter_enabled:
		correction = 0.0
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
		wheels[i].condition.cold_bar = spec.pressure_kpa / 100.0
		wheels[i].condition.reset()

func set_command(p_steer: float, p_throttle: float, p_brake: float, p_handbrake: float, allow_direction_change := true) -> void:
	_direction_change_allowed = allow_direction_change
	steer = clampf(p_steer, -1, 1)
	var gas := clampf(p_throttle, 0, 1)
	var pedal := clampf(p_brake, 0, 1)
	handbrake = clampf(p_handbrake, 0, 1)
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
		shift_time = spec.shift_duration if next > 0 and gear > 0 else 0.0
		_shift_torque = 0.0
		if shift_time > 0.0:
			for wheel in wheels:
				_shift_torque += wheel.axle_torque_nm
		gear = next
		gear_changed.emit(gear)

func reset_vehicle(pose: Transform3D) -> void:
	pending_reset = pose
	drift_control.reset()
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

func _powertrain(dt: float, speed: float, beta: float) -> float:
	esc_torque_cut = 0.0
	# Keep the gearbox settled during the short neutral phase of a transition.
	var sliding := speed > 6.0 and (absf(beta) > 0.14 or (drive_mode == 1 and absf(steering) > 0.065))
	_slide_hold = 0.18 if sliding and shift_enabled else maxf(0.0, _slide_hold - dt)
	var demand := smoothstep(0.08, 0.28, absf(beta)) * smoothstep(5, 12, speed)
	if split_enabled and speed > 0.0:
		_slide_split = maxf(demand, _slide_split - dt * 3.8)
	else:
		_slide_split = 0.0
	_front_drive = _center_split(_slide_split)
	if not engine_running or gear == 0:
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
	var index := maxi(gear, 0)
	var ratio := spec.ratios[index]
	# Don't kick down as the car rotates and the longitudinal projection
	# of velocity falls in a drift. Release the hold as speed dies away.
	var hold_gear := shift_enabled and _slide_hold > 0.0 and speed > 6.0
	if supported and not manual and gear > 0 and shift_time == 0 and not hold_gear:
		var road_rpm := absf(speed) / spec.rear_radius * spec.final_drive * 60 / TAU
		# Include normal driven-wheel slip so the limiter does not cycle
		# before a shift. A spinning tire alone must not trigger an upshift.
		var shift_rpm := clampf(output, road_rpm, road_rpm * 1.12) * ratio
		if shift_rpm > spec.redline - float(mode_profile.up_margin) and gear + 1 < spec.ratios.size():
			_shift(gear + 1)
		elif gear > 1 and road_rpm * ratio < float(mode_profile.down_rpm) and _predicted_rpm(gear - 1) < spec.redline - 300.0:
			_shift(gear - 1)
	# Manual shifts start between ticks, automatic shifts here. Advance
	# both clutch ramps on the same clock, including the first tick.
	shift_time = maxf(0, shift_time - dt)
	ratio = spec.ratios[maxi(gear, 0)]
	# A press of a digital pedal rolls on torque, especially when
	# re-engaging the clutch after the handbrake. Brakes cut it immediately.
	var request := 0.0 if handbrake > 0.2 or service > 0.05 else drive
	var response := float(mode_profile.throttle_rate)
	engine_demand = move_toward(engine_demand, request, dt * (response if request > engine_demand else 9.0))
	if not supported:
		engine_demand = minf(engine_demand, request)
	var clutch := 900 + 2200 * engine_demand if gear <= 1 else 900.0
	rpm = move_toward(rpm, minf(spec.redline, maxf(clutch, output * ratio)), dt * 22000)
	var torque := spec.torque(rpm) * engine_demand * ratio * spec.final_drive * spec.efficiency
	if manual and gear > 1:
		# Anti-stall clutch slips below idle. Tall gears cannot launch like first.
		torque *= lerpf(1.0 / gear, 1.0, smoothstep(0,1300,output*ratio))
	# Rev limiting must use axle speed even while the tachometer catches up.
	var headroom := (spec.redline - output * ratio) * TAU / (60.0 * ratio * spec.final_drive)
	var last_force := 0.0
	for i in 4:
		if (_front_drive if i < 2 else 1.0-_front_drive) > 0:
			last_force += wheels[i].force.x * signi(gear)
	var resistance := maxf(0.0, last_force * spec.rear_radius)
	torque = minf(torque, maxf(0.0, resistance + 2.0 * spec.wheel_inertia * headroom / dt))
	if gear < 0:
		torque *= 1.0 - smoothstep(spec.reverse_kmh - 4.0, spec.reverse_kmh, -speed * 3.6)
	traction_control = false
	if handbrake > 0.2:
		_coast_engagement = 0.0
		return 0.0
	if service > 0.05:
		torque = 0.0
	if start_enabled and torque > 0:
		# A developing slide must not release extra launch torque.
		var engagement := smoothstep(15, 24, absf(speed))
		var launch_limit := mass * lerpf(5.15, 6.65, smoothstep(0, 1.8, absf(speed))) * spec.rear_radius
		if tcs_enabled:
			# One traction budget. Avoid imposing the straight-line clutch
			# calibration on an AWD axle with additional available grip.
			launch_limit = maxf(launch_limit, _axle_capacity() * 0.98)
		elif spec.front_drive == 0.0:
			# Feed the launch clutch in progressively on a steered RWD start.
			# No wheel speed feedback or individual braking with TCS off.
			var turn := smoothstep(0.0, 0.48, absf(steering))
			var lateral := speed * speed * absf(tan(steering)) / spec.wheelbase
			var corner := smoothstep(4.0, 9.0, lateral)
			launch_limit *= (1.0 - 0.27 * turn) * (1.0 - 0.30 * road_wetness) * (1.0 - 0.44 * corner)
		torque = lerpf(minf(torque, launch_limit), torque, engagement)
	# ESC can unload the driven axle during a developing sideslip even with
	# traction control off. Wheelspin alone never requests this correction.
	if stability_enabled and speed > 4.0 and handbrake < 0.1 and supported and torque > 0:
		# The centre of mass travels sideways even in a tight, rolling turn.
		# At low speed require rear slip to distinguish a spin from parking.
		var rear_slip := absf(wheels[2].slip_angle + wheels[3].slip_angle) * 0.5
		var moving := maxf(smoothstep(7.0, 11.0, speed), smoothstep(0.13, 0.22, rear_slip))
		var onset := float(mode_profile.esc_threshold) * 0.24
		var slide := smoothstep(onset, onset + 0.08, absf(beta))
		esc_torque_cut = 0.96 * slide * moving * get_assist_strength("esc")
		torque *= 1.0 - esc_torque_cut
	if tcs_enabled and torque > 0:
		var capacity := _axle_capacity()
		# On split surfaces, trade some acceleration for less yaw. Use
		# surface friction here so ordinary roll doesn't cut the throttle.
		var split := lerpf(absf(wheels[2].profile.x-wheels[3].profile.x),absf(wheels[0].profile.x-wheels[1].profile.x),_front_drive)
		capacity *= 1.0 - (0.29 if drive_mode == 0 else 0.10) * smoothstep(0.25, 0.85, split)
		traction_control = torque > capacity
		torque = minf(torque, capacity)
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
	return minf(drag, grip * spec.coast_grip_share)

func _axle_capacity(coasting := false) -> float:
	var total := INF
	for i in [0,2]:
		var share := _front_drive if i == 0 else 1.0-_front_drive
		if share <= 0.0: continue
		var grip := (wheels[i].limit_n + wheels[i+1].limit_n) * wheels[i].rest.y if coasting else _drive_capacity(wheels[i])+_drive_capacity(wheels[i+1])
		total = minf(total,grip/share)
	return total

func _drive_capacity(wheel: Wheel) -> float:
	var demand := absf(wheel.side_response)
	var side := minf(1.0, demand)
	var reserve := 0.96 if drive_mode == 0 else lerpf(0.72, 0.98, smoothstep(0.72, 1.4, demand))
	# Trade some lateral reserve for drive once rolling. Retain the launch
	# calibration and restore the reserve on a saturated contact.
	var rolling := smoothstep(5.0, 11.0, absf(wheel.longitudinal))
	var road := 0.76 if drive_mode == 0 else 0.66
	var target := road - 0.30 * (1.0 - get_assist_strength("tcs"))
	reserve = lerpf(reserve, minf(reserve, target), rolling * (1.0 - smoothstep(1.05, 1.55, demand)))
	var capacity := wheel.limit_n * wheel.rest.y * sqrt(1.0 - reserve * side * side)
	# At launch use slip speed. The low-speed tire regularization allows
	# about 1 m/s of tread deflection speed near peak force.
	var spin := (wheel.omega * wheel.rest.y - wheel.longitudinal) * signi(gear) / maxf(9.0, absf(wheel.longitudinal))
	var onset := float(mode_profile.tcs_onset)
	return capacity * (1.0 - 0.8 * smoothstep(onset, onset + 0.15, spin))

# A clutch LSD transfers torque from the faster half-shaft to the slower.
# Predict unequal ground reactions when the open split exceeds one
# contact's capacity. This lets a nearly locked axle transmit torque
# before the low-grip wheel has spun up for an entire chassis tick.
func _differential(torque: float, dt: float, first := 2) -> float:
	var lock := spec.diff_power_lock if torque * signi(gear) > 0 else spec.diff_coast_lock
	# VehicleSpec selects the axle differential character. Open allows
	# natural wheel speed difference, LSD limits it with preload and lock,
	# while locked couples both shafts for off-road and launch use.
	match spec.differential_type:
		0:
			lock = 0.0
		2:
			lock = 1.0
			# A locked axle should not create an infinite impulse on a split
			# surface. Keep its transfer bounded by the requested torque.

	var preload_torque := spec.diff_preload * spec.diff_preload_response
	var capacity := spec.diff_preload + absf(torque) * lock
	capacity = preload_torque + absf(torque) * lock
	var delta := wheels[first+1].omega - wheels[first].omega
	var half := absf(torque) * 0.5
	var left := wheels[first].limit_n * wheels[first].rest.y
	var right := wheels[first+1].limit_n * wheels[first+1].rest.y
	# Only use static locking for a pronounced split in capacity. Small
	# load differences in a normal corner should allow wheel differentiation.
	var reaction := minf(maxf(0.0, half - minf(left, right)), absf(left - right) * 0.5)
	reaction *= smoothstep(0.35, 0.70, absf(left - right) / maxf(1.0, left + right))
	reaction *= 1.0 - smoothstep(0.0, 3.0, absf(delta))
	var transfer := delta * spec.wheel_inertia / (2.0 * dt) + signf((left - right) * torque) * reaction
	return clampf(transfer, -capacity, capacity)

func _steer(dt: float, speed: float, side_speed: float, yaw: float, beta: float) -> void:
	var lock := deg_to_rad(spec.steering_deg)
	var max_angle := lock
	# Use last tick's front contacts so the grip estimate precedes this
	# steering command, without probing or applying tire forces twice.
	if speed_enabled:
		var falloff: float = mode_profile.falloff
		if drive_mode != 2:
			falloff *= steering_grip.road_boost(dt, speed, steer, beta, wheels[0], wheels[1])
		else:
			# Longer wheelbases need more angle for the same drift entry arc.
			falloff *= minf(1.0, pow(2.68 / spec.wheelbase, 2.0))
		max_angle = steering_grip.update(dt, speed, steer, beta, lock, falloff, wheels[0], wheels[1])
	# Retain countersteering authority when the tail steps out at speed.
	var slide := smoothstep(0.04, 0.30, absf(beta)) * smoothstep(3, 10, speed)
	if beta * steer > 0:
		var counter_lock := minf(lock, absf(beta) + 0.10)
		max_angle = lerpf(max_angle, maxf(max_angle, counter_lock), slide)
	steering_limit = max_angle
	var assist := 0.0
	if counter_enabled:
		assist = (beta + yaw * 0.16) * slide * maxf(0.58, mode_profile.countersteer) * (1.0 - handbrake * 0.45)
	correction = move_toward(correction, clampf(assist, -0.38, 0.38), dt * 2.4)
	# Caster pulls a released rack toward the direction of travel of the
	# front contact patches. Full steering input always overrides it.
	var align := 0.0
	if drift_enabled and wheels[0].grounded and wheels[1].grounded:
		var front_speed := side_speed - yaw * spec.wheelbase * (1.0 - loaded_front_share)
		align = drift_control.align(dt, speed, front_speed, beta, steer, slide, spec.front_drive)
	else:
		drift_control.reset()
	var target := clampf(steer * max_angle + correction + align, -lock, lock)
	if speed_enabled:
		target = steering_rack.update(dt, speed, steering, target, steer, slide, wheels[0], wheels[1])
	var rate := 2.8 * steering_rack.return_gain if is_zero_approx(steer) else 1.65 + 0.65 * slide
	# Slow small rack motions at speed but allow fast countersteering.
	var fast := smoothstep(18.0, 40.0, absf(speed))
	var response := lerpf(0.020, 0.085, fast) * smoothstep(12.0, 18.0, absf(speed)) * (1.0 - slide)
	if speed_enabled and response > 0.0 and drive_mode != 2:
		target = lerpf(steering,target,1.0-exp(-dt * steering_rack.return_gain / response))
	steering = move_toward(steering, target, dt * rate * float(mode_profile.rack_rate))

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
	for i in 4:
		var wheel := wheels[i]
		if i >= 2:
			wheel.cornering_stiffness = 9.6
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
		wheel.prepare_contact(state.step, spec.tire_limit(wheel.load_n, grip), spec.relaxation_length)
		available += wheel.limit_n
	return available

# Return the wheel to brake. Don't request a yaw rate the current surfaces
# can't sustain, particularly when both axles are on wet pavement or ice.
func _stability_wheel(speed: float, yaw: float, curvature: float, available: float) -> int:
	stability = 0.0
	if not stability_enabled or absf(speed) <= 4.0 or handbrake >= 0.1 or available <= 0.0:
		return -1
	var yaw_limit := minf(10.0, available / mass) / absf(speed)
	var yaw_error := yaw + clampf(speed * curvature, -yaw_limit, yaw_limit)
	var threshold := float(mode_profile.esc_threshold)
	stability = signf(yaw_error * speed) * clampf((absf(yaw_error) - threshold) * 1.1, 0, 1)
	if is_zero_approx(stability):
		return -1
	# Outside front for oversteer. Inside rear for understeer, preserving
	# steering authority at the saturated front axle.
	var axle := 0 if yaw_error * yaw > 0.0 else 2
	return axle + int(stability > 0.0)

func _apply_contact(state: PhysicsDirectBodyState3D, wheel: Wheel, motor: float, stopping: float, regulate: bool) -> void:
	var tire := wheel.tire(state.step, motor, stopping, spec.wheel_inertia, regulate)
	# Static friction at a locked contact resists gravity even at zero slip.
	if stopping > 0 and absf(wheel.longitudinal) < 0.6 and absf(wheel.omega) < 0.5:
		var share := 0.25 if service > 0 else 0.5
		var hold := -mass * share * (state.total_gravity.dot(wheel.forward) + 15 * wheel.longitudinal)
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
	var torque := _powertrain(dt, speed, beta)
	if opposing:
		torque = 0.0
	brake_system.update(dt, service, handbrake, speed, beta, drive_mode, int(parking_enabled))
	var bias := brake_system.bias(spec.front_bias)
	var front := torque * _front_drive
	var rear := torque - front
	var front_diff := _differential(front,dt,0) if spec.front_drive > 0 else 0.0
	var rear_diff := _differential(rear,dt) if spec.front_drive < 1 else 0.0
	for i in 4:
		var wheel := wheels[i]
		var diff := front_diff if i < 2 else rear_diff
		var motor := (front if i < 2 else rear)*0.5 + (diff if i%2 == 0 else -diff)
		var stopping := brake_system.pressure * spec.brake_torque * (bias if i < 2 else 1.0 - bias)
		if i >= 2:
			stopping += brake_system.parking * spec.handbrake_torque
		if (front if i < 2 else rear) != 0.0:
			# Selective braking lets the loaded wheel keep driving on split grip.
			if tcs_enabled and torque * signi(gear) > 0.0:
				var surplus := motor * signi(gear) - _drive_capacity(wheel)
				if surplus > 0.0 and wheel.slip * signi(gear) > 0.04:
					stopping += surplus * smoothstep(0.04, 0.12, wheel.slip * signi(gear))
					traction_control = true
		if i == esc_wheel:
			stopping += absf(stability) * 1150
		_apply_contact(state, wheel, motor, stopping, abs_enabled and (i < 2 or handbrake < 0.1))
	state.apply_central_force(-v * v.length() * spec.drag)
