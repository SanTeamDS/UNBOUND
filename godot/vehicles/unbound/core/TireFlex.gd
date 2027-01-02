extends RefCounted

# Normalized sidewall deflection. Wheel applies the combined-slip curve.
var _flex := 0.0
var aligning_nm := 0.0

func reset() -> void:
	_flex = 0.0
	aligning_nm = 0.0

func update(dt: float, angle: float, speed: float, stiffness: float, relaxation: float,
		load_n: float, reference_n: float, camber_rad: float, sliding := 0.0) -> float:
	if load_n <= 0.0:
		reset()
		return 0.0
	# A longer loaded patch relaxes more slowly and needs more slip per
	# unit of normalized force. Preserve the reference tire at nominal load.
	var bias := (load_n - reference_n) / (load_n + reference_n) if reference_n > 0.0 else 0.0
	var length_m := maxf(0.01, relaxation * (1.0 + 0.24 * bias))
	var rate := maxf(18.0, maxf(absf(speed), 2.5) / length_m)
	# Positive camber means the wheel top leans toward local right.
	var thrust := 0.10 * sin(camber_rad) * smoothstep(0.0, 2.5, absf(speed))
	var target := (thrust - angle) * stiffness * (1.0 - 0.18 * bias)
	# A sliding contact still generates friction but cannot store the
	# full rolling deflection for the instant the hub starts rolling again.
	# Sliding friction still deforms the carcass up to the lateral force
	# carried by the sliding patch, rather than the elastic slip demand.
	var scrub := -sin(angle) * 0.85
	_flex = lerpf(_flex, lerpf(target, scrub, sliding), 1.0 - exp(-maxf(dt, 0.0) * rate))
	# Estimate about local up for forward travel. Pneumatic trail falls
	# away as sliding spreads through the patch near peak demand.
	var trail_m := 0.045 * (1.0 + 0.24 * bias) / (1.0 + 2.0 * _flex * _flex)
	aligning_nm = load_n * tanh(_flex) * trail_m * clampf(speed / 2.5, -1.0, 1.0)
	return lerpf(_flex, target, sliding)
