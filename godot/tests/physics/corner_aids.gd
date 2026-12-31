extends SceneTree

const Stack := preload("res://vehicles/unbound/core/DrivingAssistStack.gd")
const Wheel := preload("res://vehicles/unbound/core/Wheel.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _initialize() -> void:
	var holder := Node3D.new()
	var left := Wheel.new(holder, Vector3(-1, 0.4, 1), RID(), 1)
	var right := Wheel.new(holder, Vector3(1, 0.4, 1), RID(), 1)
	for w in [left, right]:
		w.grounded = true
		w.paved = true
		w.load_n = 4000
		w.limit_n = 4000
		w.longitudinal = 20
		w.omega = 50
		w.side_response = 0.8
		w.force = Vector2(0, 2400)
	check(is_equal_approx(Stack.longitudinal_room(left), 0.8), "Friction circle")
	var brake := Stack.corner_brake(left, 0.08, 0.14)
	check(brake > 0 and brake < 1, "Progressive brake release")
	check(Stack.corner_brake(left, 0.22, 0.14) == 1, "Strong spin")
	left.road_wetness = 1.0
	check(Stack.corner_brake(left, 0.08, 0.14) > brake, "Wet road")
	left.road_wetness = 0.0
	var cut := Stack.corner_cut(0.5, 0.075, 0.09, 0.03, left, right)
	check(cut > 0 and cut < 0.5, "Stable bend")
	check(Stack.corner_cut(0.5, -0.075, 0.09, -0.03, right, left) == cut, "Mirrored turn")
	check(Stack.corner_cut(0.5, 0.075, 0.09, 0.3, left, right) == 0.5, "Yaw error")
	check(Stack.corner_cut(0.5, 0.18, 0.09, 0.03, left, right) == 0.5, "Large sideslip")
	left.hydro = 0.4
	check(Stack.corner_brake(left, 0.08, 0.14) == 1, "Hydro TCS")
	check(Stack.corner_cut(0.5, 0.075, 0.09, 0.03, left, right) == 0.5, "Hydro ESC")
	left.hydro = 0
	left.contact.available = 0.55
	check(Stack.longitudinal_room(left) == 0, "Grip recovery")
	left.contact.available = 1
	left.force.y = 4000
	check(Stack.corner_brake(left, 0.08, 0.14) == 1, "Saturated contact")
	left.force.y = 0
	left.grounded = false
	check(Stack.longitudinal_room(left) == 0, "Airborne")
	left.grounded = true
	left.limit_n = 0
	check(Stack.longitudinal_room(left) == 0, "Unloaded patch")
	check(Stack.wheel_budget(left, 1, false, 0.14, 0) == 0, "Zero torque without grip")


	holder.free()
	print("Corner aid failures ", failures)
	quit(int(failures > 0))
