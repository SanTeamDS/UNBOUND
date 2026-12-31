extends SceneTree

const Patch := preload("res://vehicles/unbound/core/ContactPatch.gd")
const Sport := preload("res://vehicles/unbound/core/Sport.tscn")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	for curve in Patch.CURVES:
		var patch := Patch.new()
		var shoulder: float = curve.x + 0.5
		var force := patch.solve(0, shoulder, 10, 1, curve, 0, false)
		print("Shoulder ", shoulder, " force ", force.y)
		check(force.y > 0.987 and force.y < 1.0, "Progressive breakaway")
		# Freeze the recovering ceiling at the static response at unit demand.
		# The force slope must change smoothly through that crossing.
		var ceiling := Patch._curve_scale(1.0, curve)
		patch.available = ceiling
		var left := patch.solve(0, 0.999, 10, 1, curve, 0, false).y
		var mid := patch.solve(0, 1, 10, 1, curve, 0, false).y
		var right := patch.solve(0, 1.001, 10, 1, curve, 0, false).y
		check(left < mid and mid < right and right <= ceiling, "Recovery slope")
		check(absf(right - 2 * mid + left) < 0.00002, "Recovery kink")
		var last := mid
		for i in 180:
			var force_now := patch.solve(0, 1, 10, 1, curve, 0.1, false).y
			check(force_now >= last - 0.000001 and force_now <= ceiling + 0.000001, "Grip overshoot")
			last = force_now
		check(is_equal_approx(last, ceiling), "Settled contact")
	var car = Sport.instantiate()
	root.add_child(car)
	car.set_drive_mode(2)
	for wheel in car.wheels:
		wheel.grounded = true
		wheel.load_n = 3500
		wheel.limit_n = 4000
	for choices in [{}, {"aid_counter":1}, {"aid_drift":1}]:
		car.set_assists(choices)
		car.set_command(0, 0, 0, 0)
		car._steer(0.2, 18, 6, 0.5, 0.32)
		check(car.steering > 0 if choices.is_empty() else is_zero_approx(car.steering), "Caster opt-out")
	car.set_assists({})
	car.set_command(1, 1, 0, 0)
	car._steer(0.2, 18, 6, 0.5, 0.32)
	check(car.steering > 0 and car.drift_control._angle == 0, "Driver opposite lock")
	car.set_command(0, 1, 0, 0)
	car.wheels[0].load_n = 0
	car._steer(0.2, 18, 6, 0.5, 0.32)
	check(is_zero_approx(car.steering), "No caster on unloaded front")
	car.free()
	print("Slide response failures ", failures)
	quit(int(failures > 0))
