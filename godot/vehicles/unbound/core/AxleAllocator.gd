extends RefCounted

const Spec := preload("VehicleSpec.gd")
const Wheel := preload("Wheel.gd")

# A clutch LSD transfers torque from the faster half-shaft to the slower.
static func lock_capacity(spec: Spec, gear: int, torque: float) -> float:
	var lock := spec.diff_power_lock if torque * signi(gear) > 0 else spec.diff_coast_lock
	# VehicleSpec selects the axle differential character. Open allows
	# natural wheel speed difference, LSD limits it with preload and lock,
	# while locked couples both shafts for off-road and launch use.
	match spec.differential_type:
		0:
			return 0.0
		2:
			lock = 1.0
			# A locked axle should not create an infinite impulse on a split
			# surface. Keep its transfer bounded by the requested torque.

	var preload_torque := spec.diff_preload * spec.diff_preload_response
	return preload_torque + absf(torque) * lock

# Initial estimate for brake allocation and unsupported wheels only.
static func transfer(spec: Spec, wheels: Array[Wheel], gear: int, torque: float, dt: float, first: int) -> float:
	var capacity := lock_capacity(spec, gear, torque)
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

# Reflected crank inertia resists the mean axle speed only. The difference
# between wheel speeds still sees just the two hubs and the clutch LSD.
static func integrate_pair(left: Wheel, right: Wheel, dt: float, inertia: float, reflected: float, use_abs: bool, capacity := 0.0, clutch := false) -> void:
	var count := maxi(left.tire_steps(dt, inertia), right.tire_steps(dt, inertia))
	var step := dt / (count * inertia)
	var common_step := dt / (count * (2.0 * inertia + reflected))
	var transferred := 0.0
	# A friction pack takes finite time to equalize the hubs. A spool does not.
	var response := 1.0
	if clutch:
		# Allow the normal wheel speed difference in a bend. Large unequal
		# tread slip takes up the compliance, still within clutch capacity.
		var shear := smoothstep(0.25, 1.0, absf(left.slip - right.slip))
		var relaxation := lerpf(0.015, 0.003, shear)
		# A large friction split loads the clutch before speed divergence
		# develops. Preserve static lock up to the same breakaway torque.
		var contrast := smoothstep(0.30, 0.70, absf(left.profile.x - right.profile.x))
		response = 1.0 - (1.0 - contrast) * exp(-dt / (count * relaxation))
	for wheel in [left, right]:
		if capacity > 0.0:
			wheel.axle_torque_nm -= wheel.diff_nm
		wheel.begin_tire(dt, wheel.axle_torque_nm, wheel.brake_request_nm, inertia, use_abs, count)
	for j in count:
		var a := left.net_torque()
		var b := right.net_torque()
		var mean := (a + b) * common_step
		var split := (a - b) * 0.5 * step
		var free_sum := left.omega + right.omega + 2.0 * mean
		left.advance_hub(mean + split)
		right.advance_hub(mean - split)
		# Brake impulses are limited by ABS and hub speed. Return the part
		# carried by the flywheel to the common rotation only.
		if left.brake_request_nm > 0.0 or right.brake_request_nm > 0.0:
			var reaction := (free_sum - left.omega - right.omega) * (0.5 - common_step / step)
			left.omega += reaction
			right.omega += reaction
		if capacity > 0.0:
			# Equal and opposite clutch impulses after tire and brake reactions.
			# Never reverse the relative rotation or change the mean speed.
			var impulse := clampf(0.5 * response * (right.omega - left.omega), -capacity * step, capacity * step)
			left.omega += impulse
			right.omega -= impulse
			transferred += impulse
	if capacity > 0.0:
		left.diff_nm = transferred * inertia / dt
		right.diff_nm = -left.diff_nm
		left.axle_torque_nm += left.diff_nm
		right.axle_torque_nm += right.diff_nm
	left.force = left.end_tire(dt, count)
	right.force = right.end_tire(dt, count)
