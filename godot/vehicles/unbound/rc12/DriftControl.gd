extends RefCounted

var _angle := 0.0

func reset() -> void:
	_angle = 0.0

# Return only the caster contribution in radians. The rack owns steering rate.
func align(dt: float, speed: float, front_speed: float, beta: float,
		steer: float, slide: float, front_drive: float) -> float:
	var free := 1.0 - clampf(absf(steer), 0.0, 1.0)
	if speed <= 0.0 or slide <= 0.0 or free <= 0.0:
		reset()
		return 0.0
	var direction := atan2(front_speed, maxf(speed, 1.0))
	var drive := clampf(front_drive, 0.0, 1.0)
	var caster := lerpf(0.60, 0.95, smoothstep(0.28, 0.58, absf(beta)))
	# Driven front tires need some slip angle to pull the car out of a slide.
	var target := direction * caster * clampf(slide, 0.0, 1.0) * (1.0 - 0.08 * drive)
	target *= free
	if direction * steer < 0.0:
		target *= 1.0 - smoothstep(0.0, 0.35, absf(steer))
	# Never retain an old steering direction through a transition or exceed
	# the live contact angle on exit. Ease in again after a reversal.
	_angle = clampf(_angle, minf(target, 0.0), maxf(target, 0.0))
	# RWD needs caster to catch the slide within one 60 Hz rack update.
	var response := 0.008 if drive == 0.0 else lerpf(0.024, 0.040, drive)
	_angle = lerpf(_angle, target, 1.0 - exp(-maxf(dt, 0.0) / response))
	return _angle
