extends RefCounted

# Normalized sidewall deflection. Wheel applies the combined-slip curve.
var _flex := 0.0
var aligning_nm := 0.0
# A saturated brush cannot store the unbounded energy implied by its raw
# normalized sliding demand. SI joules, updated with actual capped patch work.
var stored_work_j := 0.0
var work_capacity_j := 0.0
var lateral_heat_w := 0.0
var _work_limit_n := 0.0

func reset() -> void:
	_flex = 0.0
	aligning_nm = 0.0
	stored_work_j = 0.0
	work_capacity_j = 0.0
	lateral_heat_w = 0.0
	_work_limit_n = 0.0

# The small-angle brush corresponds to compliance L/(C_alpha * limit).
# Cap extension at the existing physical tread-travel bound. This is a
# conservative elastic energy estimate, not a second grip multiplier.
func set_work_capacity(limit_n:float, relaxation:float, stiffness:float, max_travel:float) -> void:
	_work_limit_n = maxf(limit_n, 0.0)
	var elastic_travel := minf(maxf(relaxation,0.0)/maxf(stiffness,0.001),maxf(max_travel,0.0))
	work_capacity_j = 0.5 * _work_limit_n * elastic_travel
	stored_work_j = minf(stored_work_j, work_capacity_j)

# Resistive work can charge the finite elastic state; excess becomes heat.
# Returning work may assist current slip briefly, but cannot exceed energy
# actually stored during preceding loaded contact. Lowering Fy never expands
# the already-approved combined force circle or changes longitudinal torque.
func limit_returned_work(force_y:float, lateral:float, dt:float) -> float:
	lateral_heat_w = 0.0
	if dt <= 0.0:return force_y
	var signed_work := force_y * lateral * dt
	if signed_work > 0.0:
		var returned := minf(stored_work_j, signed_work)
		stored_work_j -= returned
		return force_y * (returned / signed_work)
	var utilization := clampf(absf(force_y) / maxf(_work_limit_n,0.001), 0.0, 1.0)
	var before := stored_work_j
	stored_work_j = minf(work_capacity_j * utilization * utilization, before - signed_work)
	lateral_heat_w = maxf(0.0, (before - signed_work - stored_work_j) / dt)
	return force_y

func update(dt: float, angle: float, speed: float, stiffness: float, relaxation: float,
		load_n: float, reference_n: float, camber_rad: float) -> float:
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
	_flex = lerpf(_flex, target, 1.0 - exp(-maxf(dt, 0.0) * rate))
	# Estimate about local up for forward travel. Pneumatic trail falls
	# away as sliding spreads through the patch near peak demand.
	var trail_m := 0.045 * (1.0 + 0.24 * bias) / (1.0 + 2.0 * _flex * _flex)
	aligning_nm = load_n * tanh(_flex) * trail_m * clampf(speed / 2.5, -1.0, 1.0)
	return _flex
