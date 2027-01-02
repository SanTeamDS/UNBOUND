extends RefCounted

var _angle := 0.0

func reset() -> void:
	_angle = 0.0

# Gentle intervention on entry, full recovery authority for a large slide.
func recovery_gain(beta: float, strength: float) -> float:
	return lerpf(strength, 1.0, smoothstep(0.13, 0.31, absf(beta))) if strength > 0 else 0.0

# A held turn button requests a sustained slide. Anticipate its growth
# from yaw in excess of the turn rate the road can support.
func catch_amount(speed: float, beta: float, yaw: float, steer: float, strength: float) -> float:
	if speed <= 0.0 or beta * steer >= 0.0:
		return 0.0
	var growth := maxf(0.0, signf(beta) * yaw - 8.0 / maxf(speed, 4.0))
	var predicted := absf(beta) + 0.30 * growth
	var slow := 1.0 - smoothstep(6.0, 10.0, speed)
	predicted += 0.12 * slow * maxf(0.0, signf(beta) * yaw) * smoothstep(0.0, 0.12, absf(beta))
	# Give a sustained deep input more angle at road speed. Keep full
	# recovery once rotation outruns the supported yaw rate.
	var intent := smoothstep(0.45, 1.0, absf(steer)) * smoothstep(10.0, 16.0, speed)
	predicted -= 0.245 * intent * (1.0 - smoothstep(0.20, 0.65, growth))
	return smoothstep(0.06, 0.32, predicted) * smoothstep(3.0, 5.0, speed) * strength

# Reserve some lateral grip once the rear wheels spin. The engine ramp
# still controls transients. Never raise the driver's pedal request.
func pedal(request: float, spin: float, beta: float, speed: float, wetness: float, strength: float) -> float:
	var cap := lerpf(0.82, 0.52, wetness) - 0.32 * smoothstep(0.13, 0.36, absf(beta))
	var blend := smoothstep(0.12, 0.26, spin) * smoothstep(5.0, 12.0, speed) * smoothstep(0.0, 0.6, wetness)
	# Don't restore full power as forward velocity falls during rotation.
	var slide := smoothstep(0.15, 0.40, absf(beta)) * smoothstep(3.0, 5.0, speed) * (1.0 - smoothstep(10.0, 15.0, speed))
	cap = lerpf(cap, 0.22 - 0.15 * smoothstep(0.4, 0.65, absf(beta)), slide)
	# A smooth pedal retains a positive slope all the way to full demand.
	# Let a previously locked wheel roll up before managing wheelspin.
	slide *= smoothstep(0.0, 0.12, spin)
	var metered := request * cap / (cap + (1.0 - cap) * request)
	return lerpf(request, metered, maxf(blend, slide) * strength)

# The rear contact patches share longitudinal and lateral force. Scale
# the torque budget with the pedal, independently of steering direction.
func rear_torque(torque: float, capacity: float, lateral: float, speed: float, drive: float, strength: float,
		beta: float = 0.0) -> float:
	var loaded := smoothstep(0.06, 0.20, lateral) * smoothstep(0.5, 2.5, speed)
	# Tight turns generate substantial rear slip from yaw alone. Keep
	# throttle authority until the body itself starts to slide.
	var tight := 1.0 - smoothstep(6.0, 10.0, speed)
	var share := lerpf(0.56, 0.125, smoothstep(0.21, 0.52, lateral))
	share = lerpf(share, 1.0, tight * (1.0 - smoothstep(0.06, 0.24, absf(beta))))
	# Don't multiply a partial pedal by the full cornering penalty while
	# the rear axle is crossing neutral. Retain the full sliding budget.
	var transition := (1.0 - smoothstep(0.08, 0.26, absf(beta))) * (1.0 - smoothstep(9.0, 15.0, speed))
	var pedal := drive + 0.85 * drive * (1.0 - drive) * transition
	return lerpf(torque, minf(torque, capacity * share * pedal), loaded * strength)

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

# Let a brief pull initiate rotation before easing into the catch.
# A slow car has less time to spare before its forward speed collapses.
func release_lock(speed: float, beta: float, yaw: float, steer: float,
		strength: float, hand: float, drive: float, wet: float) -> float:
	var release := catch_amount(speed, beta, yaw, steer, 1.0)
	var rolling := smoothstep(10.0, 15.0, speed)
	if hand > 0.1:
		# Let the driver initiate rotation. Anticipate a fast spin earlier,
		# especially when forward speed is already falling.
		var turning := maxf(0.0, signf(beta) * yaw)
		var onset := smoothstep(0.06, 0.24, absf(beta) + 0.06 * turning)
		var deep := smoothstep(0.85, 1.0, absf(steer)) * smoothstep(10.0, 15.0, speed)
		var entry := smoothstep(0.055, 0.12, absf(beta)) * (1.0 - smoothstep(0.13, 0.23, absf(beta)))
		onset *= 1.0 - deep * lerpf(0.28, 0.10, smoothstep(16.0, 20.0, speed)) * entry
		# Keep more yaw reserve on wet pavement at low speed.
		var delay := smoothstep(4.0 + 4.0 * wet, 10.0 + 3.0 * wet, speed)
		return release * lerpf(1.0, onset, delay)
	# On dry, slow entries leave room for power to develop the slide.
	var low := smoothstep(7.0, 10.0, speed) * (1.0 - rolling) * (1.0 - wet)
	var opening := smoothstep(0.7, 1.0, absf(steer)) * (1.0 - smoothstep(0.14, 0.27, absf(beta)))
	release *= 1.0 - 0.45 * low * opening
	return release * lerpf(1.0, strength, rolling) * smoothstep(0.0, 0.08, drive)

# Follow the velocity at the front axle. Ease out when yaw reverses,
# and give opposite lock back to the driver as soon as they take over.
func slide_align(dt: float, speed: float, front_speed: float, beta: float, yaw: float,
		steer: float, release: float, slide: float, front_drive: float, drive: float, wet: float) -> float:
	var intent := steer * (1.0 - release)
	var angle := align(dt, speed, front_speed, beta, intent, slide, front_drive)
	if front_drive == 0.0:
		var damping := clampf(yaw * 0.12 - signf(beta) * 0.11, -0.22, 0.22) + (intent - steer) * 0.13
		var bias := damping * slide * drive * (1.0 - absf(intent)) * smoothstep(0.10, 0.25, absf(beta))
		angle = signf(angle) * maxf(0.0, absf(angle) + signf(angle) * bias)
	var unwind := maxf(0.0, -signf(beta) * yaw)
	angle *= 1.0 - 0.65 * smoothstep(0.35, 1.1, unwind) * wet
	if intent * beta > 0.0:
		angle *= 1.0 - smoothstep(0.0, 0.35, absf(intent))
	return angle
