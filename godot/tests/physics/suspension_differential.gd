extends SceneTree

const Suspension := preload("res://vehicles/unbound/core/SuspensionV2.gd")
const Spec := preload("res://vehicles/unbound/core/VehicleSpec.gd")
var failures := 0

func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		push_error(label)

func _init() -> void:
	var spec := Spec.new()
	# Static equilibrium and progressive bump stops are the suspension
	# invariants used by all three vehicle resources.
	check(is_equal_approx(Suspension.support(0.0, spec.travel, 0.0, spec.frequency.x, spec.damping, 0, true), 9.81), "static equilibrium")
	check(Suspension.support(spec.travel * 0.95, spec.travel, 0.0, spec.frequency.x, spec.damping, 0, true) > Suspension.support(spec.travel * 0.75, spec.travel, 0.0, spec.frequency.x, spec.damping, 0, true), "bump progression")
	check(Suspension.support(spec.travel * 1.1, spec.travel, 2.0, spec.frequency.x, spec.damping, 0, true) > 9.81, "compression damping")
	check(Suspension.support(spec.travel * 0.5, spec.travel, -2.0, spec.frequency.x, spec.damping, 0, true) < Suspension.support(spec.travel * 0.5, spec.travel, 0.0, spec.frequency.x, spec.damping, 0, true), "rebound damping")
	# Differential modes expose predictable lock behavior for tuning and
	# prevent an accidental open/locked regression in vehicle resources.
	check(spec.differential_type == 1, "default LSD mode")
	check(spec.diff_power_lock > spec.diff_coast_lock, "power/coast lock ordering")
	check(spec.diff_preload > 0.0, "differential preload")
	spec.differential_type = 0
	check(spec.differential_type == 0, "open differential selectable")
	spec.differential_type = 2
	check(spec.differential_type == 2, "locked differential selectable")
	print("Suspension/differential failures ", failures)
	quit(1 if failures else 0)
