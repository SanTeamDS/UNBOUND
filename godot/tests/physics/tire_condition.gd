extends SceneTree

const TireCondition := preload("res://vehicles/unbound/core/TireCondition.gd")
var failures := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failures += 1


func _initialize() -> void:
	var tire := TireCondition.new()
	var wet := TireCondition.new()
	var coarse := TireCondition.new()
	check(tire.grip_factor == 1.0, "Initial grip")
	for i in 7200:
		tire.update(1.0 / 60.0, 20000.0, 20.0, 0.0)
		wet.update(1.0 / 60.0, 20000.0, -20.0, 1.0)
		if i == 1199:
			check(tire.grip_factor == 1.0, "Stable grip for 20 seconds")
	coarse.update(120.0, 20000.0, 20.0, 0.0)
	check(is_equal_approx(tire.temperature_c, coarse.temperature_c), "Step independence")
	check(tire.temperature_c > wet.temperature_c and wet.temperature_c > 20.0, "Wet cooling")
	check(tire.pressure_bar > wet.pressure_bar and wet.pressure_bar > 2.2, "Pressure rise")
	check(is_equal_approx(tire.wear, 0.1) and tire.wear == wet.wear, "Wear from slip work")
	check(tire.grip_factor > 0.9 and tire.grip_factor < 0.99, "Moderate drift penalty")
	print("120 s drift: ", tire.temperature_c, " C, ", tire.pressure_bar, " bar, grip ", tire.grip_factor)
	var wear_before := tire.wear
	tire.update(60.0, -100.0, 30.0, 0.0)
	coarse.update(60.0, 0.0, 0.0, 0.0)
	check(tire.temperature_c < coarse.temperature_c and tire.wear == wear_before, "Coasting")
	tire.update(1800.0, 50000.0, 0.0, 0.0)
	check(tire.wear == 1.0 and tire.grip_factor >= 0.77, "Bounded degradation")
	tire.reset()
	check(tire.temperature_c == 20.0 and tire.pressure_bar == 2.2
		and tire.wear == 0.0 and tire.grip_factor == 1.0, "Reset")
	print("Tire condition failures ", failures)
	quit(1 if failures else 0)
