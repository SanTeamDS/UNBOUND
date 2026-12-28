extends RefCounted

# Multiply the return rate and divide the filter time constant by this gain.
var return_gain := 1.0
var _contact_time := 0.0

func reset() -> void:
	return_gain = 1.0
	_contact_time = 0.0

func update(dt: float, speed: float, current: float, target: float, steer: float,
		slide: float, left, right) -> float:
	if not left.grounded or not right.grounded or minf(left.load_n, right.load_n) <= 0.0:
		reset()
		return target
	_contact_time = minf(0.16, _contact_time + maxf(dt, 0.0))
	# Keep manual commands, caster and countersteer at the original rate.
	if steer != 0.0 or target != 0.0 or slide != 0.0 or current == 0.0 or absf(speed) <= 1.0:
		return_gain = 1.0
		return target
	# Wheel rotates about -Y, so a positive moment unwinds a positive angle.
	var restoring_nm: float = signf(current) * (left.flex.aligning_nm + right.flex.aligning_nm)
	if restoring_nm <= 3.0:
		return_gain = 1.0
		return target
	var contact := smoothstep(0.0, 0.16, _contact_time)
	var strength := smoothstep(3.0, 75.0, restoring_nm) * smoothstep(1.0, 8.0, absf(speed))
	return_gain = lerpf(return_gain, 1.0 + 0.25 * contact * strength, 1.0 - exp(-maxf(dt, 0.0) / 0.045))
	return target

# Fixed progressive ratio. No speed, surface, yaw or slip feedback.
func direct(command: float, lock: float) -> float:
	return lock * command * (0.11 + 0.89 * command * command)
