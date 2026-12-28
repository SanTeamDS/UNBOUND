extends RefCounted

const Wheel = preload("Wheel.gd")
var _reserve := 1.0

func reset() -> void:
	_reserve = 1.0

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
