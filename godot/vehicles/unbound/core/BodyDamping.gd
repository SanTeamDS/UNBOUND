extends RefCounted

# Additional low-speed damping per unit corner mass (1/s).
# Comfort, Sport, Drift, Realism.
const RATES := [0.85, 1.10, 0.45, 0.60]

static func apply(wheels: Array, omega: Vector3, mass_kg: float, mode: int) -> void:
	if mass_kg <= 0.0 or (omega.x == 0.0 and omega.z == 0.0):
		return
	var normal: Vector3 = wheels[0].normal
	var origin: Vector3 = wheels[0].offset
	var gain := 1.0
	var speeds := Vector4.ZERO
	for i in 4:
		var wheel = wheels[i]
		# Opposite load changes cancel as vectors only on a common normal.
		if not wheel.grounded or wheel.normal != normal or wheel.load_n <= 0.0:
			return
		if absf(normal.dot(wheel.offset - origin)) > 0.005:
			return
		speeds[i] = normal.dot(wheel.velocity)
		var nominal: float = wheel.reference_n if wheel.reference_n > 0.0 else mass_kg * 9.81 * 0.25
		var ratio: float = wheel.load_n / nominal
		gain = minf(gain, smoothstep(0.10, 0.35, ratio))
		gain = minf(gain, 1.0 - smoothstep(1.6, 2.0, ratio))
		gain = minf(gain, 1.0 - smoothstep(0.30, 0.75, absf(speeds[i])))
		gain = minf(gain, 1.0 - smoothstep(0.045, 0.070, absf(wheel.compression)))
		if gain <= 0.0:
			return

	# All corners moving into the road together can be a soft touchdown.
	gain *= smoothstep(-0.035, 0.0, speeds[speeds.max_axis_index()])
	# Vertical velocity is omega.z * x - omega.x * z. Use half spans
	# so heave and the longitudinal COM offset cancel out of the pairs.
	var front: float = omega.z * (wheels[1].rest.x - wheels[0].rest.x) * 0.5
	var rear: float = omega.z * (wheels[3].rest.x - wheels[2].rest.x) * 0.5
	var pitch: float = omega.x * (wheels[2].rest.z - wheels[0].rest.z) * 0.5
	var delta := Vector4(front - pitch, -front - pitch, rear + pitch, -rear + pitch)
	# Reject positive work at the actual patches on tilted or moving ground.
	if delta.dot(speeds) > 0.0:
		return
	var scale: float = mass_kg * 0.25 * RATES[mode] * gain
	for i in 4:
		if delta[i] != 0.0:
			scale = minf(scale, 0.08 * wheels[i].load_n / absf(delta[i]))
	for i in 4:
		wheels[i].load_n += scale * delta[i]
