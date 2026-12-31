extends RefCounted

var available := 1.0

# Linear elastic region, quadratic shoulder with zero slope at peak, then
# a gradual fall to sliding friction. Both components use the same scale.
const PEAK := 1.38
const LINEAR := 2.0 - PEAK
# Peak demand, sliding fraction, falloff, recovery time (s).
const CURVES := [
	Vector4(PEAK, 0.82, 0.42, 0.055), # Sport
	Vector4(1.46, 0.85, 0.35, 0.070), # Hatch
	Vector4(1.41, 0.86, 0.40, 0.090), # Offroad
]

static func traction_scale(demand: float) -> float:
	return _curve_scale(demand, CURVES[0])

static func _curve_scale(demand: float, curve: Vector4) -> float:
	var linear := 2.0 - curve.x
	if demand <= linear:
		return 1.0
	if demand < curve.x:
		var extension := demand - linear
		return 1.0 - extension * extension / (2.0 * (curve.x - linear) * demand)
	var excess := demand - curve.x
	# Progressive tread breakaway. Flatten the initial drop but retain
	# the calibrated fully sliding coefficient and peak location.
	excess *= 1.0 - 0.30 / (1.0 + excess * excess)
	return (curve.y + (1.0 - curve.y) / (1.0 + excess * excess * curve.z)) / demand

# Beyond peak driving slip, tread renewal is set by the faster belt.
# Preserve braking, near-peak stiffness and the shared friction circle.
func solve(ratio: float, side: float, stiffness: float, limit: float,
		curve: Vector4, recovery: float, driving: bool) -> Vector2:
	var longitudinal := ratio * stiffness
	if driving:
		var excess := maxf(0.0, absf(ratio) - curve.x / stiffness)
		longitudinal /= 1.0 + excess * smoothstep(0.0, 0.35, excess)
	var demand := Vector2(longitudinal, side)
	var magnitude := demand.length()
	var scale := _curve_scale(magnitude, curve)
	var ceiling := magnitude * scale if magnitude > curve.x else 1.0
	available = minf(ceiling, lerpf(available, ceiling, recovery))
	# Round the crossover between the recovering limit and elastic force.
	# Shrink the blend to zero at equilibrium to preserve the static curve.
	if available < ceiling:
		var width := minf(0.055, ceiling - available)
		var over := magnitude * scale - available
		if over >= width:
			scale = available / magnitude
		elif over > -width:
			var delta := width + over
			scale -= delta * delta / (4.0 * width * magnitude)
	return demand * (limit * scale)
