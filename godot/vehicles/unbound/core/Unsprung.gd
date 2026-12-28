extends RefCounted

# Short road inputs first deflect the tire, then move the hub. Only
# integrate the part of travel unexplained by the rigid body's motion.
const KG := Vector3(39.0, 33.0, 62.0)
const STIFFNESS := Vector3(224000, 175000, 245000)
var deflection := 0.0
var _speed := 0.0
var _last := 0.0
var _contact := false

func reset() -> void:
	_contact = false
	deflection = 0.0
	_speed = 0.0

func update(dt: float, stroke: float, body_rate: float, kind: int) -> float:
	if not _contact or dt <= 0.0:
		_last = stroke
		_contact = true
		return stroke
	var step := stroke - _last - body_rate * dt
	_last = stroke
	# Absorb numerical noise in the estimate of ground height.
	var input := signf(step) * maxf(0, absf(step) - 0.0007)
	if is_zero_approx(input) and absf(deflection) < 0.00001 and absf(_speed) < 0.001:
		deflection = 0.0
		_speed = 0.0
		return stroke
	var w := sqrt(STIFFNESS[kind] / KG[kind])
	# Closed form of a critically damped hub response at constant road height.
	var x := clampf(deflection + input, -0.012, 0.026)
	var decay := exp(-w * dt)
	var b := _speed + w * x
	deflection = (x + b * dt) * decay
	_speed = (_speed - w * b * dt) * decay
	return stroke - deflection
