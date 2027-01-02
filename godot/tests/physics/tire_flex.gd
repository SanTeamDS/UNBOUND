extends SceneTree

const Flex = preload("res://vehicles/unbound/core/TireFlex.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _init() -> void:
	var tire := Flex.new()
	var dt := 1.0 / 60.0
	var first := tire.update(dt, 0.05, 20, 8, 0.55, 4000, 4000, 0)
	check(is_equal_approx(first, -0.4 * (1.0 - exp(-dt * 20 / 0.55))), "Reference transient")
	var split := Flex.new()
	for i in 2:
		split.update(dt / 2, 0.05, 20, 8, 0.55, 4000, 4000, 0)
	check(is_equal_approx(split.aligning_nm, tire.aligning_nm), "Step subdivision")
	check(tire.update(dt, 0, 20, 8, 0.55, 4000, 4000, 0) < 0, "Sidewall memory")
	var nominal := tire.update(1, 0.05, 20, 8, 0.55, 4000, 4000, 0)
	var moment := tire.aligning_nm
	check(is_equal_approx(nominal, -0.4) and moment < 0, "Reference force and torque")
	tire.update(1, -0.05, 20, 8, 0.55, 4000, 4000, 0)
	check(is_equal_approx(tire.aligning_nm, -moment), "Mirror symmetry")
	tire.update(1, 0.35, 20, 8, 0.55, 4000, 4000, 0)
	check(absf(tire.aligning_nm) < absf(moment), "Trail loss")
	var light := tire.update(1, 0.05, 20, 8, 0.55, 2000, 4000, 0)
	var heavy := tire.update(1, 0.05, 20, 8, 0.55, 8000, 4000, 0)
	check(light < nominal and nominal < heavy and heavy < 0, "Load sensitivity")
	check(tire.update(1, 0, 20, 8, 0.55, 4000, 4000, 0.04) > 0, "Camber thrust")
	check(tire.update(dt, 0.1, 20, 8, 0.55, 0, 4000, 0) == 0 and tire.aligning_nm == 0, "Lift")
	check(tire.update(dt, 0, 20, 8, 0.55, 4000, 4000, 0) == 0, "Recontact")
	for direction in [-1.0, 1.0]:
		tire.reset()
		var angle := 0.15 * float(direction)
		tire.update(0.3, angle, 9, 8, 0.55, 4000, 4000, 0, 1.0)
		var released := tire.update(dt, angle, 9, 8, 0.55, 4000, 4000, 0)
		var recovered := tire.update(0.4, angle, 9, 8, 0.55, 4000, 4000, 0)
		check(released * angle < 0 and absf(released) < absf(recovered), "Progressive regrip")
		check(absf(recovered + angle * 8) < 0.002, "Rolling stiffness restored")
	print("Tire flex failures ", failures)
	quit(1 if failures else 0)
