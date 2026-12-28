extends RefCounted
## Normal Auto only: preserve deliberate driver's share without increasing lock.
## All values are radians. The caller owns the standard rack rate and filter.
const WEAK_INPUT := 0.20
const STRONG_INPUT := 0.80
const OPPOSING_FRACTION := 0.35
const LEGACY_CAP := 0.38

static func protect(value: float, driver: float, requested_angle: float) -> float:
	if value * requested_angle >= 0.0:
		return value
	# Weak/neutral corrections remain at their original authority. A strong
	# conflicting command retains at least 65% of its available rack angle.
	var authority := smoothstep(WEAK_INPUT, STRONG_INPUT, absf(driver))
	var envelope := lerpf(LEGACY_CAP, absf(requested_angle) * OPPOSING_FRACTION, authority)
	return clampf(value, -envelope, envelope)
\n