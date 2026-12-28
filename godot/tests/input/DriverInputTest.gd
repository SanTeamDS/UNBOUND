extends SceneTree

# godot --headless --path godot --fixed-fps 60 --script res://tests/input/DriverInputTest.gd
class Recorder extends RigidBody3D:
	var command := Vector4.ZERO

	func set_command(turn: float, gas: float, brake: float, hand: float) -> void:
		command = Vector4(turn, gas, brake, hand)

var driver := preload("res://vehicles/unbound/core/DriverInput.tscn").instantiate()
var car := Recorder.new()
var checks := 0
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label + " command=" + str(car.command))

func tick(count := 1) -> void:
	for i in count:
		driver._physics_process(1.0 / 60)

func touch(id: int, point: Vector2, down := true, cancel := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = id
	event.position = point
	event.pressed = down
	event.canceled = cancel
	root.push_input(event, true)

func drag(id: int, point: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = id
	event.position = point
	root.push_input(event, true)

func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func stick(x: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = 12
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = x
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	tick()

func run() -> void:
	car.freeze = true
	root.add_child(car)
	driver.force_touch = true
	root.add_child(driver)
	driver.bind_vehicle(car)
	driver.set_physics_process(false)
	driver.pad = -1
	await process_frame
	check(driver.steering_mode == 0 and driver.buttons.visible, "default buttons")
	touch(0, driver.regions[0].get_center())
	tick()
	check(car.command.x < -0.06, "first button tick")
	tick(14)
	check(is_equal_approx(car.command.x, -1.0), "full lock")
	drag(0, driver.regions[1].get_center())
	tick(9)
	check(car.command.x > 0.0, "countersteer crosses neutral")
	touch(0, Vector2.ZERO, false)
	tick()
	check(car.command.x == 0.0, "release after reversal")
	key(KEY_D, true)
	tick(15)
	check(is_equal_approx(car.command.x, 1.0), "physical D")
	key(KEY_D, false)
	tick(9)
	check(car.command.x == 0.0, "keyboard return")
	key(KEY_LEFT, true)
	tick()
	check(car.command.x < 0, "left arrow")
	key(KEY_LEFT, false)
	tick()
	check(driver._axis_value(0.13, 0.14) == 0, "stick deadzone")
	check(driver._axis_value(-1, 0.14) == -1, "stick endpoint")
	var last := 0.0
	for i in range(15, 101):
		var value: float = driver._axis_value(i * 0.01, 0.14)
		check(value > last and value <= 1.0, "monotonic stick response")
		last = value
	driver.set_steering_mode(1)
	driver.pad = 12
	stick(1.0)
	check(car.command.x == 1, "stick response in one tick")
	stick(-1.0)
	check(car.command.x == -1, "stick reversal in one tick")
	stick(0.1)
	check(car.command.x == 0, "stick returns inside deadzone")
	touch(9, driver.slider.get_center())
	stick(1.0)
	check(car.command.x == 0, "active slider owns steering over stick")
	stick(0.0)
	touch(9, Vector2.ZERO, false)
	driver.pad = -1
	for mirrored in [false, true]:
		driver.left_handed = mirrored
		driver._layout()
		test_slider(mirrored)
	driver.set_steering_mode(0)
	check(driver.left_handed and driver.steering_finger == -1, "layout kept after mode change")
	print("DriverInput: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func test_slider(mirrored: bool) -> void:
	var center: Vector2 = driver.slider.get_center()
	var edge: Vector2 = Vector2.RIGHT * driver.slider.size.x * 0.45
	var gas: Vector2 = driver.regions[2].get_center()
	check((center.x > gas.x) == mirrored, "mirrored layout")
	touch(1, center)
	touch(2, gas)
	touch(3, driver.regions[4].get_center())
	tick()
	check(car.command == Vector4(0, 1, 0, 1), "neutral + gas + handbrake")
	drag(1, center + edge)
	tick()
	check(car.command == Vector4(1, 1, 0, 1), "full right in one tick")
	touch(4, center - edge)
	drag(4, center - edge)
	touch(4, center, false)
	tick()
	check(driver.steering_finger == 1 and car.command.x == 1, "exclusive steering finger")
	drag(1, center - edge * 3)
	tick()
	check(car.command.x == -1, "clamped outside slider")
	drag(1, center + edge * 0.4)
	tick()
	check(car.command.x > 0 and car.command.x < 0.5, "partial steering")
	touch(2, gas, true, true)
	tick()
	check(car.command.y == 0 and car.command.w == 1 and car.command.x > 0, "cancel gas only")
	touch(5, driver.regions[3].get_center())
	touch(1, center, true, true)
	drag(1, gas)
	tick(9)
	check(car.command == Vector4(0, 0, 1, 1) and driver.steering_finger == -1, "cancel steering")
	touch(5, center, false)
	touch(3, center, false)
	tick()
	check(car.command == Vector4.ZERO, "release pedals")
	touch(6, center + edge)
	touch(7, gas)
	tick()
	paused = true
	check(car.command == Vector4.ZERO and driver.steering_finger == -1 and driver.touches.is_empty(), "pause")
	paused = false
	tick()
	drag(6, center + edge)
	drag(7, gas)
	tick()
	check(car.command == Vector4.ZERO, "ignore old fingers on resume")
	touch(8, center - edge)
	tick()
	check(car.command.x == -1, "fresh touch on resume")
	touch(8, center, false)
	tick(9)
	check(car.command.x == 0, "slider return")
