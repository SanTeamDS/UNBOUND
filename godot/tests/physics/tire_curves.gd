extends SceneTree

const Wheel = preload("res://vehicles/unbound/core/Wheel.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	var hub := Node3D.new()
	var previous_slide := 0.0
	for kind in 3:
		var wheel := Wheel.new(hub, Vector3.UP * 0.32, RID(), 1)
		wheel.tire_kind = kind
		wheel.velocity = Vector3.FORWARD * 20.0
		wheel.prepare_contact(0.1, 4000, 0.5)
		wheel.omega = 20.0 / wheel.rest.y
		var peak: float = Wheel.CURVES[kind].x
		var previous := 0.0
		for i in range(801):
			var demand := i * 0.01
			wheel.side_response = demand
			var fraction := wheel.tire(1.0 / 60, 0, 0, 1.5, false).y / 4000.0
			check(fraction <= 1.00001 and absf(fraction - previous) < 0.011, "Curve continuity")
			check(fraction >= previous if i <= roundi(peak * 100) else fraction <= previous, "Single peak")
			if kind == 0:
				check(absf(fraction - demand * Wheel.traction_scale(demand)) < 0.00001, "Sport compatibility")
			previous = fraction
		check(previous > previous_slide and previous < 0.92, "Distinct sliding friction")
		previous_slide = previous
		var reference := 0.0
		for hz in [30, 60, 120]:
			var dt := 1.0 / float(hz)
			wheel.side_response = 8.0
			wheel.tire(dt, 0, 0, 1.5, false)
			wheel.side_response = -peak
			var recovered := 0.0
			for j in range(roundi(hz * 0.1)):
				recovered = -wheel.tire(dt, 0, 0, 1.5, false).y / 4000.0
			check(recovered > previous and recovered < 0.999, "Gradual recovery")
			if hz == 30:
				reference = recovered
			check(absf(recovered - reference) < 0.011, "Recovery rate across physics ticks")
		wheel.prepare_contact(0.1, 0, 0.5)
		wheel.prepare_contact(0.1, 4000, 0.5)
		wheel.side_response = peak
		check(is_equal_approx(wheel.tire(0.01, 0, 0, 1.5, false).y, 4000), "Grip after liftoff")
		for sign_x in [-1, 1]:
			wheel.omega = (20.0 + sign_x * 2.0 * peak) / wheel.rest.y
			var patch := wheel.tire(1.0 / 720, 0, 0, 1.5, false)
			check(patch.length() <= 4000.01 and patch.y > 0 and patch.y < 3000, "Shared grip")
			check(is_equal_approx(patch.x * sign_x, patch.y), "Combined slip direction")
	hub.free()
	print("Tire curve failures ", failures)
	quit(1 if failures else 0)
