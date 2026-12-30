extends RefCounted

var _angle := 0.0

func reset() -> void:
	_angle = 0.0

# A held turn button requests a sustained slide. Anticipate its growth
# from yaw in excess of the turn rate the road can support.
func catch_amount(speed: float, beta: float, yaw: float, steer: float, strength: float) -> float:
	if speed <= 0.0 or beta * steer >= 0.0:
		return 0.0
	var growth := maxf(0.0, signf(beta) * yaw - 8.0 / maxf(speed, 4.0))
	var predicted := absf(beta) + 0.30 * growth
	var slow := 1.0 - smoothstep(6.0, 10.0, speed)
	predicted += 0.12 * slow * maxf(0.0, signf(beta) * yaw) * smoothstep(0.0, 0.12, absf(beta))
	return smoothstep(0.06, 0.32, predicted) * smoothstep(3.0, 5.0, speed) * strength

# Reserve some lateral grip once the rear wheels spin. The engine ramp
# still controls transients. Never raise the driver's pedal request.
func pedal(request: float, spin: float, beta: float, speed: float, wetness: float, strength: float) -> float:
	var cap := lerpf(0.82, 0.52, wetness) - 0.32 * smoothstep(0.13, 0.36, absf(beta))
	var blend := smoothstep(0.12, 0.26, spin) * smoothstep(5.0, 12.0, speed) * smoothstep(0.0, 0.6, wetness)
	# Don't restore full power as forward velocity falls during rotation.
	var slide := smoothstep(0.15, 0.40, absf(beta)) * smoothstep(3.0, 5.0, speed) * (1.0 - smoothstep(10.0, 15.0, speed))
	cap = lerpf(cap, 0.22 - 0.15 * smoothstep(0.4, 0.65, absf(beta)), slide)
	return lerpf(request, minf(request, cap), maxf(blend, slide) * strength)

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
