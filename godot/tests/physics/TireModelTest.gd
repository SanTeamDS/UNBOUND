extends SceneTree

var failures := 0

func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		push_error(label)

func _init() -> void:
	var model := preload("res://vehicles/unbound/core/TireModel.gd")
	check(model.combined_slip(0.0, 0.0, 20.0) == 0.0, "Zero combined slip")
	check(model.friction_scale(0.16) > 0.95, "Peak friction")
	check(model.friction_scale(1.0) < 0.9, "Sliding friction falloff")
	check(model.aquaplaning_fraction(10.0, 12.0, 230.0, 3500.0) < 0.05, "Low speed water grip")
	check(model.aquaplaning_fraction(32.0, 12.0, 230.0, 3500.0) > 0.8, "High speed water loss")
	check(model.aquaplaning_fraction(25.0, 12.0, 230.0, 3500.0, 3.0) > model.aquaplaning_fraction(25.0, 12.0, 230.0, 3500.0, 8.0), "Worn tread reaches hydro earlier")
	check(model.water_drag(0.0, 10.0) == 0.0, "Zero speed water drag")
	check(model.water_drag(20.0, 10.0) > model.water_drag(10.0, 10.0) * 3.9, "Water drag is quadratic")
	print("TireModelTest failures ", failures)
	quit(1 if failures else 0)
