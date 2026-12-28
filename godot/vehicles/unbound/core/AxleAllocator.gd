extends RefCounted

const Spec := preload("VehicleSpec.gd")
const Wheel := preload("Wheel.gd")

# A clutch LSD transfers torque from the faster half-shaft to the slower.
# Predict unequal ground reactions when the open split exceeds one
# contact's capacity. This lets a nearly locked axle transmit torque
# before the low-grip wheel has spun up for an entire chassis tick.
static func transfer(spec: Spec, wheels: Array[Wheel], gear: int, torque: float, dt: float, first: int) -> float:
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
	var capacity := preload_torque + absf(torque) * lock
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
