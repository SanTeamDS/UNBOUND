extends SceneTree

class Car extends RigidBody3D:
	var speed_enabled := true
	var turn := 0.0
	var strength := 1.0

	func get_assist_strength(_key: String) -> float:
		return strength

	func set_command(value: float, _gas: float, _brake: float, _park: float) -> void:
		turn = value

var driver := preload("res://vehicles/unbound/core/DriverInput.tscn").instantiate()
var car := Car.new()
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func tick(count := 1) -> float:
	for i in count:
		driver._physics_process(1.0 / 60)
	return car.turn

func stick(value: float) -> float:
	var event := InputEventJoypadMotion.new()
	event.device = 12
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	return tick()

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	root.add_child(car)
	root.add_child(driver)
	driver.bind_vehicle(car)
	driver.select_pad(12)
	tick()
	driver.held_mask = 2
	var slow := tick(3)
	car.linear_velocity = Vector3.FORWARD * 35
	driver.steer = 0.0
	var fast := tick(3)
	check(fast > 0 and fast < slow, "Short button press at speed")
	check(tick(20) == 1, "Held button reaches full lock")
	driver.held_mask = 1
	check(tick(9) < 0, "Countersteer crosses centre quickly")
	driver.held_mask = 0
	check(tick() == 0, "Quick release")
	car.speed_enabled = false
	driver.held_mask = 2
	check(is_equal_approx(tick(3), slow), "Disabled aid restores digital rate")
	driver.held_mask = 0
	tick(3)
	var key := InputEventKey.new()
	key.keycode = KEY_LEFT
	key.pressed = true
	car.speed_enabled = true
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	check(is_equal_approx(tick(3), -fast), "Keyboard matches buttons")
	key = key.duplicate()
	key.pressed = false
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	tick(3)
	car.speed_enabled = false
	var raw := stick(0.55)
	car.speed_enabled = true
	var shaped := tick()
	check(shaped > 0 and shaped < raw, "Stick precision")
	car.strength = 0.5
	check(is_equal_approx(tick(), (raw + shaped) * 0.5), "Soft aid halves stick shaping")
	car.strength = 1.0
	check(stick(-1) == -1 and stick(0) == 0, "Immediate stick reversal and neutral")
	driver.set_steering_mode(1)
	driver.steering_finger = 1
	driver.analog = -raw
	check(is_equal_approx(tick(), -shaped), "Slider matches stick")
	car.linear_velocity = Vector3.FORWARD * 20
	var middle := absf(tick())
	check(shaped < middle and middle < raw, "Intermediate sensitivity")
	car.linear_velocity = Vector3.ZERO
	check(is_equal_approx(tick(), -raw), "Parking sensitivity")
	driver.free()
	car.free()
	print("AdaptiveInput failures ", failures)
	quit(1 if failures else 0)
