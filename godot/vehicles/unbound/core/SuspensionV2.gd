extends RefCounted

# Front then rear for Sport, Hatch and Offroad. Dimensionless low/high
# compression and low/high rebound coefficients relative to 2*zeta*omega.
const VALVES := [
	Vector4(0.76, 1.44, 0.94, 0.84), Vector4(0.76, 1.42, 0.94, 0.86),
	Vector4(0.76, 1.38, 0.94, 0.81), Vector4(0.76, 1.36, 0.94, 0.80),
	Vector4(0.76, 1.34, 0.94, 0.77), Vector4(0.76, 1.32, 0.94, 0.75),
]
# Added spring force at full compression as a fraction of linear force,
# then stop coefficients (m/s²) for slow compression and hard landings.
const SPRINGS := [
	Vector3(0.070, 20, 40), Vector3(0.065, 19, 39),
	Vector3(0.060, 19, 39), Vector3(0.055, 18, 38),
	Vector3(0.085, 21, 42), Vector3(0.080, 20, 41),
]

static func support(stroke: float, travel: float, rate: float, freq: float,
		damping: float, kind: int, front: bool, bump_scale := 1.0,
		rebound_scale := 1.0, bump_stop_scale := 1.0) -> float:
	var index := kind * 2 + (0 if front else 1)
	var valves: Vector4 = VALVES[index]
	var spring: Vector3 = SPRINGS[index]
	var w := TAU * freq
	var fraction := stroke / travel
	# Keep the calibrated wheel rate around ride height and in normal roll.
	var ramp := clampf(2.0 * fraction - 1.0, 0.0, 1.0)
	var elastic := w * w * (minf(stroke, travel) + travel * spring.x * ramp * ramp)
	var impact := smoothstep(0.9, 3.8, rate)
	var damped_rate := rate * lerpf(valves.x, valves.y, impact) * bump_scale
	if rate < 0.0:
		# Blend the slope of rebound force above 0.5 m/s. A deep stroke
		# retains extra rebound control as the spring releases its energy.
		var excess := maxf(-rate - 0.5, 0.0)
		var bleed := excess * excess / (excess + 0.5)
		var deep := smoothstep(0.35, 1.0, fraction)
		damped_rate = (rate * (valves.z + 0.18 * deep) + (valves.z - valves.w) * bleed) * rebound_scale
	var damper := 2.0 * damping * w * damped_rate
	# The stop can still compress after the visible wheel reaches its limit.
	var bump := clampf(fraction - 0.7, 0.0, 0.5)
	var stop := lerpf(spring.y, spring.z, impact) * bump * bump * bump_stop_scale
	return clampf(9.81 + elastic + damper + stop, 0.0, 65.0 + 55.0 * impact)
