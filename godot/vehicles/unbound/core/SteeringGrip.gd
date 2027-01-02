extends RefCounted

const Wheel = preload("Wheel.gd")
const OFFROAD_TIRE := 2
var _road_gain := 0.0
var _corner_angle := 0.0
var _held_turn := 0.0
var _reserve := 1.0
var _scrub := 0.0
var _transfer := 0.0

func reset() -> void:
	_held_turn = 0.0
	_corner_angle = 0.0
	_road_gain = 0.0
	_reserve = 1.0
	_scrub = 0.0
	_transfer = 0.0

# Preserve initial turn-in. Once both fronts are sliding, progressively
# withdraw the low-speed lock boost rather than winding on more steering
# as the vehicle slows. Never trim countersteer.
func road_boost(dt: float, speed: float, steer: float, beta: float, left: Wheel, right: Wheel) -> float:
	var target := 0.0
	if left.grounded and right.grounded and steer * beta <= 0.0:
		var slip := minf(absf(left.slip_angle), absf(right.slip_angle))
		target = smoothstep(0.10, 0.22, slip) * smoothstep(4, 9, absf(speed))
	_scrub = lerpf(_scrub, target, 1.0 - exp(-dt / 0.32))
	var boost := 0.45 * (1.0 - smoothstep(11.0, 20.0, absf(speed)))
	var falloff := 1.0 - boost * (1.0 if steer * beta > 0 else 1.0 - _scrub)
	if left.tire_kind != OFFROAD_TIRE or right.tire_kind != OFFROAD_TIRE:
		return falloff
	# The tall AWD chassis unloads the inside rear on lift. Filter the
	# signed front load transfer under engine braking only. Summing both
	# half-shafts cancels differential preload and left/right transfer.
	var transfer := 0.0
	if left.grounded and right.grounded:
		var total := maxf(left.load_n + right.load_n, 1.0)
		var overrun := smoothstep(0.0, 150.0, -left.axle_torque_nm - right.axle_torque_nm)
		transfer = overrun * (left.load_n - right.load_n) / total
	_transfer = lerpf(_transfer, transfer, 1.0 - exp(-dt / 0.10))
	var outside := smoothstep(0.25, 0.65, _transfer * steer)
	var trim := outside * smoothstep(5.0, 10.0, absf(speed))
	# Tall chassis: use less of the low-speed boost under sustained
	# large lock as lateral acceleration builds.
	var roll := smoothstep(11.0, 16.0, absf(speed)) * smoothstep(0.55, 1.0, absf(steer))
	var slip_demand := -0.5 * (left.slip_angle + right.slip_angle) * steer
	roll *= smoothstep(0.01, 0.05, slip_demand) * (1.0 - smoothstep(0.0, 0.04, steer * beta))
	return falloff + 0.8 * boost * roll + 0.34 * trim * (1.0 - smoothstep(0.0, 0.04, steer * beta))

# The geometric part of the steering angle falls with speed squared.
# The slip angle needed to generate lateral force does not. Retain the
# full speed limiter near centre, on opposite lock and at tire saturation.
static func fast_turn_scale(speed: float, steer: float, yaw: float, left: Wheel, right: Wheel,
		engine_demand: float) -> float:
	if speed <= 32.0 or steer * yaw > 0.0:
		return 1.0
	# Blend with the engine ramp so lifting the pedal unwinds progressively.
	var power := smoothstep(0.5, 1.0, engine_demand)
	var window := lerpf(smoothstep(34.0, 36.0, speed), smoothstep(32.0, 36.0, speed), power)
	var demand := smoothstep(0.45, 0.95, absf(steer)) * window
	var alpha := maxf(absf(left.slip_angle), absf(right.slip_angle))
	var reserve := 1.0 - smoothstep(0.11 + 0.025 * power, 0.15 + 0.015 * power, alpha)
	# Back off during the yaw overshoot before tire slip catches up.
	reserve *= 1.0 - smoothstep(10.5 + 1.5 * power, 14.0 + 2.0 * power, speed * absf(yaw))
	# Beyond the tested road-speed range, resume reducing available lock.
	var ratio := lerpf(30.0, 25.0, power) / minf(speed, 50.0)
	return lerpf(1.0, ratio * ratio, demand * reserve)

# At motorway speed the geometric steering angle can become smaller than
# the slip needed to use the front tires. Add only the missing angle,
# filtering tire feedback separately from the driver's steering command.
func sustained_angle(dt: float, speed: float, steer: float, beta: float, yaw: float,
		base: float, wheels: Array[Wheel], drift: bool, comfort := false, pedal := 1.0) -> float:
	# Keep Drift's existing initiation range clear of extra steering.
	var window := smoothstep(36.0, 44.0, speed) if drift else 1.0
	# Count continuous near-lock input only. Never carry the hold across centre.
	# Yaw can briefly reverse as the inside suspension unloads. A held
	# road command is still valid unless sideslip also opposes the turn.
	var opposite := steer * beta > 0.035
	if drift:
		opposite = steer * beta > 0.0 or steer * yaw > 0.0
	if drift or absf(steer) < 0.55 or speed <= 0.0 or opposite:
		_held_turn = 0.0
	else:
		_held_turn = signf(steer) * minf(0.25, maxf(0.0, signf(steer) * _held_turn) + dt)
	var full := smoothstep(0.70, 0.98, absf(steer)) * smoothstep(0.08, 0.16, absf(_held_turn))
	if not drift:
		window = smoothstep(0.07, 0.14, absf(_held_turn))
	var demand := smoothstep(0.55, 1.0, absf(steer)) * window
	if demand <= 0.0 or opposite or _corner_angle * steer < 0.0:
		_corner_angle = 0.0
		return base
	var lift := 0.0
	var supported := 0
	for i in wheels.size():
		var wheel := wheels[i]
		if not drift and (not wheel.grounded or wheel.limit_n <= 0.0):
			continue
		if not wheel.paved or not wheel.grounded or wheel.limit_n <= 0.0:
			_corner_angle = 0.0
			_held_turn = 0.0
			return base
		supported |= 1 if i < 2 else 2
		lift = maxf(lift, wheel.hydro)
	if supported != 3:
		_corner_angle = 0.0
		_held_turn = 0.0
		return base
	if lift > 0.05 and full == 0.0:
		_corner_angle = 0.0
		return base
	var left := wheels[0]
	var right := wheels[1]
	var usage := (left.force.length() + right.force.length()) / (left.limit_n + right.limit_n)
	# Integrate the remaining margin instead of chasing each transient
	# in yaw. Limit the rate in both directions to avoid rack oscillation.
	# Tire force follows the trajectory. During a direction change body
	# yaw can be high while the front contact forces are still near zero.
	var yaw_load := speed * absf(yaw) / 13.0
	if not drift:
		yaw_load = minf(yaw_load, usage + 0.35)
	var load := maxf(usage, yaw_load)
	load = maxf(load, absf(beta) / 0.105)
	# Drift runs without stability control. Leave room for powered oversteer.
	var margin := (0.60 if drift else 0.78 + 0.14 * full) - load
	# A flooded contact cannot tell us how much dry steering reserve remains.
	# Fade additional travel instead of snapping the rack back at pool entry.
	margin = lerpf(margin, minf(margin, -0.06), smoothstep(0.05, 0.55, lift))
	var delta := clampf(margin, -0.5, 0.32) * deg_to_rad(6.0 + 4.0 * full) * dt
	var missing := maxf(0.0, deg_to_rad(3.2 + 0.85 * full) - base)
	# Build the initial slip angle while the front axle still has headroom.
	# The geometric rack alone tends to zero as speed rises. Stop adding
	# early travel once the axle responds, then let feedback hold the arc.
	if not drift and delta > 0.0:
		var stiffness := maxf(1.0, 0.5 * (left.cornering_stiffness + right.cornering_stiffness))
		var entry := maxf(0.0, 0.41 / stiffness - base - absf(_corner_angle))
		var reserve := 1.0 - smoothstep(0.30, 0.68, load)
		# Ease the feedback term on lift, but keep the initial tire response.
		if comfort:
			delta *= lerpf(0.1, 1.0, smoothstep(0.15, 0.5, pedal))
		delta += entry * full * reserve * (1.0 - exp(-dt / 0.07))
	_corner_angle = signf(steer) * clampf(absf(_corner_angle) + delta * demand, 0.0, missing * demand)
	return base + absf(_corner_angle)

# During turn-in the front contacts can saturate before the body has
# rotated. Slow further winding only, never unwind the driver's rack.
static func turn_in_rate(speed: float, steer: float, yaw: float, rack: float, target: float,
		left: Wheel, right: Wheel) -> float:
	if steer * yaw >= 0.0 or rack * steer <= 0.0 or target * steer <= rack * steer:
		return 1.0
	var direction := -signf(steer)
	var slip := minf(direction * left.slip_angle, direction * right.slip_angle)
	var window := smoothstep(3.0, 5.0, speed) * (1.0 - smoothstep(12.0, 16.0, speed))
	return 1.0 - 0.85 * window * smoothstep(0.085, 0.135, slip) * smoothstep(0.48, 0.78, absf(steer))

func _lateral_budget(wheel: Wheel) -> float:
	if not wheel.grounded or wheel.limit_n <= 0.0:
		return 0.0
	# Only subtract longitudinal effort. Subtracting lateral force would
	# make the rack unwind in response to its own steering command.
	var usage := clampf(absf(wheel.force.x) / wheel.limit_n, 0.0, 1.0)
	var surface := wheel.profile.x * (1.0 - 0.92 * wheel.hydro)
	return wheel.load_n * surface * wheel.condition.grip_factor * sqrt(1.0 - usage * usage)

func update(dt: float, speed: float, steer: float, beta: float, lock: float,
		falloff: float, left: Wheel, right: Wheel) -> float:
	var load_sum := (left.load_n if left.grounded else 0.0) + (right.load_n if right.grounded else 0.0)
	if load_sum > 0.0:
		var budget := _lateral_budget(left) + _lateral_budget(right)
		var target := clampf(budget / load_sum, 0.0, 1.0)
		var tau := 0.12 if target < _reserve else 0.24
		_reserve = lerpf(_reserve, target, 1.0 - exp(-maxf(dt, 0.0) / tau))

	var base := lock / (1.0 + falloff * speed * speed)
	var blend := smoothstep(3.0, 12.0, absf(speed))
	# Release only this limiter. The controller adds extra counter-lock.
	if steer * beta > 0.0:
		blend *= 1.0 - smoothstep(0.04, 0.30, absf(beta)) * smoothstep(0.0, 0.15, absf(steer))
	return base * (1.0 - 0.45 * blend * (1.0 - _reserve))


# At speed the geometric steering angle shrinks faster than tire slip
# needed for cornering. Add lock only on a loaded, dry road with margin.
func road_angle(dt: float, speed: float, steer: float, beta: float, yaw: float,
		base: float, comfort: bool, wheels: Array[Wheel], wetness: float) -> float:
	var onset := 28.0 if wheels[0].tire_kind == OFFROAD_TIRE else 24.0
	var demand := smoothstep(0.18, 0.90, absf(steer)) * smoothstep(onset, 40.0, speed)
	if demand <= 0.0 or wetness > 0.0 or steer * yaw > 0.0 or steer * beta > 0.0:
		_road_gain = 0.0
		return base
	for wheel in wheels:
		if not wheel.grounded or wheel.surface != "dry" or wheel.limit_n <= 0.0 or wheel.load_n <= 0.0:
			_road_gain = 0.0
			return base
	var left := wheels[0]
	var right := wheels[1]
	var usage := (left.force.length() + right.force.length()) / (left.limit_n + right.limit_n)
	var slip := maxf(absf(left.slip_angle), absf(right.slip_angle))
	var reserve := (1.0 - smoothstep(0.68, 0.92, usage)) * (1.0 - smoothstep(0.085, 0.14, slip))
	var worst := maxf(left.force.length() / left.limit_n, right.force.length() / right.limit_n)
	reserve *= 1.0 - smoothstep(0.85, 0.98, worst)
	reserve *= 1.0 - smoothstep(0.035, 0.075, absf(beta))
	# Filter measured feedback, never the driver's release or change of sign.
	_road_gain = lerpf(_road_gain, reserve, 1.0 - exp(-dt / 0.09))
	return base * (1.0 + (0.62 if comfort else 0.44) * demand * _road_gain)
