extends SceneTree

const PAD := 12
var lab: Node
var checks := 0
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func axis(which: JoyAxis, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = PAD
	e.axis = which
	e.axis_value = value
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func button(which: JoyButton, down: bool, device := PAD) -> void:
	var e := InputEventJoypadButton.new()
	e.device = device
	e.button_index = which
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func tap(which: JoyButton, device := PAD) -> void:
	button(which, true, device)
	button(which, false, device)

func tick() -> void:
	lab.driver._physics_process(1.0/60)

func run() -> void:
	lab = load("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	current_scene = lab
	await process_frame
	var driver: Node = lab.driver
	var car: Node = lab.car
	driver.select_pad(PAD)
	driver.trigger_zone = 0.1
	driver.bumper_pedals = false
	tick()
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.08)
	tick()
	check(car.throttle == 0, "Trigger noise")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.55)
	axis(JOY_AXIS_LEFT_X, -1.0)
	button(JOY_BUTTON_A, true)
	tick()
	check(is_equal_approx(car.throttle, 0.5) and driver.steer == -1 and car.handbrake == 1, "Combined inputs")
	button(JOY_BUTTON_A, false)
	axis(JOY_AXIS_LEFT_X, 0)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0)
	car.linear_velocity = Vector3.FORWARD * 12
	axis(JOY_AXIS_TRIGGER_LEFT, 1)
	tick()
	check(car.brake == 1 and car.braking and car.handbrake == 0, "Brake lamps")
	car.linear_velocity = Vector3.ZERO
	tick()
	check(car.gear > 0, "Held LT stays on brake")
	axis(JOY_AXIS_TRIGGER_LEFT, 0)
	tick()
	axis(JOY_AXIS_TRIGGER_LEFT, 0.6)
	tick()
	check(car.gear < 0 and not car.braking, "Repress LT for reverse")
	axis(JOY_AXIS_TRIGGER_LEFT, 0)
	axis(JOY_AXIS_TRIGGER_RIGHT, 1)
	tick()
	check(car.gear > 0, "RT restores forward")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0)
	var view: int = lab.camera_mode
	tap(JOY_BUTTON_Y, PAD + 1)
	check(lab.camera_mode == view, "Ignore other gamepad")
	tap(JOY_BUTTON_Y)
	check(lab.camera_mode == (view + 1) % 4, "Change camera")
	axis(JOY_AXIS_RIGHT_X, 0.02)
	lab._follow(0.016)
	check(lab.orbit.x == 0, "Look drift")
	axis(JOY_AXIS_RIGHT_X, 1)
	lab._follow(0.016)
	check(lab.orbit.x < 0, "Look right")
	axis(JOY_AXIS_RIGHT_X, 0)
	var mode: int = lab.drive_mode
	for step in range(1, 5):
		tap(JOY_BUTTON_X)
		check(lab.drive_mode == (mode + step) % 4 and lab.car.drive_mode == lab.drive_mode, "Drive mode")
	tap(JOY_BUTTON_BACK)
	check(paused and lab.radial.visible, "Back opens radial")
	axis(JOY_AXIS_LEFT_Y, -1.0)
	tap(JOY_BUTTON_A)
	check(lab.radial.page == 0, "Stick selects driving")
	axis(JOY_AXIS_LEFT_Y, 0)
	axis(JOY_AXIS_LEFT_X, -0.6)
	axis(JOY_AXIS_LEFT_Y, 0.8)
	button(JOY_BUTTON_A, true)
	tick()
	check(not paused and lab.drive_mode == 3 and car.handbrake == 0, "Confirm Normal without handbrake")
	check(lab.radial.labels[3].begins_with("Normal") and lab.hud.mode_button.text.contains("Normal"), "Normal has stable id 3 in both menus")
	button(JOY_BUTTON_A, false)
	axis(JOY_AXIS_LEFT_X, 0)
	axis(JOY_AXIS_LEFT_Y, 0)
	tick()
	tap(JOY_BUTTON_BACK)
	tap(JOY_BUTTON_B)
	check(not paused and not lab.menu.visible, "Cancel radial")
	lab._process(0.016)
	var lights: bool = lab.headlights
	tap(JOY_BUTTON_DPAD_UP)
	check(lab.headlights != lights, "Headlights")
	for i in [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_DOWN]:
		tap(i)
		check(lab.road_lights.signal_mode == {JOY_BUTTON_DPAD_LEFT:-1, JOY_BUTTON_DPAD_RIGHT:1, JOY_BUTTON_DPAD_DOWN:2}[i], "Signals")
	var wipers: int = lab.menu.state.wipers
	tap(JOY_BUTTON_LEFT_SHOULDER)
	check(lab.menu.state.wipers == (wipers+1)%4, "Wipers")
	car.position.x = 9
	button(JOY_BUTTON_B, true)
	lab._process(0.3)
	check(not paused and car.position.x == 9, "B does not pause or reset early")
	lab._process(0.4)
	check(car.position.x == 0, "Hold B resets")
	button(JOY_BUTTON_B, false)
	axis(JOY_AXIS_TRIGGER_RIGHT, 1)
	tick()
	tap(JOY_BUTTON_START)
	check(paused and lab.menu.visible and car.throttle == 0, "Pause clears gas")
	var original: Dictionary = lab.menu.state.duplicate()
	tap(JOY_BUTTON_A)
	check(lab.menu.picker.visible and lab.menu.state == original, "Opening preset keeps current settings")
	tap(JOY_BUTTON_DPAD_DOWN)
	tap(JOY_BUTTON_START)
	check(lab.menu.picker.visible and lab.menu.state == original, "Start cannot save a pending preset")
	lab.menu.items.deselect_all()
	tap(JOY_BUTTON_A)
	check(not lab.menu.picker.visible and lab.menu.state == original, "Empty selection is harmless")
	var old_vehicle: int = lab.menu.state.vehicle
	tap(JOY_BUTTON_DPAD_DOWN)
	check(lab.menu.tabs.get_child(lab.menu.section_index).has_focus(),"Header stops on active tab")
	tap(JOY_BUTTON_DPAD_DOWN)
	check(lab.menu.controls.physics_model.has_focus(), "D-pad focuses physics selector")
	for i in lab.menu.CATEGORIES["Автомобиль"].find("vehicle"):
		tap(JOY_BUTTON_DPAD_DOWN)
	check(lab.menu.controls.vehicle.has_focus(), "D-pad reaches vehicle selector")
	var step := -1 if old_vehicle == 2 else 1
	tap(JOY_BUTTON_DPAD_RIGHT if step == 1 else JOY_BUTTON_DPAD_LEFT)
	check(lab.menu.state.vehicle == old_vehicle + step and not lab.menu.picker.visible, "Horizontal input changes vehicle immediately")
	tap(JOY_BUTTON_DPAD_LEFT if step == 1 else JOY_BUTTON_DPAD_RIGHT)
	check(lab.menu.state.vehicle == old_vehicle and lab.menu.controls.vehicle.has_focus(), "Opposite input restores vehicle in place")
	tap(JOY_BUTTON_A)
	tap(JOY_BUTTON_DPAD_DOWN)
	tap(JOY_BUTTON_RIGHT_SHOULDER)
	tap(JOY_BUTTON_A, PAD + 1)
	check(lab.menu.picker.visible and lab.menu.state.vehicle == old_vehicle, "Only active pad can confirm")
	tap(JOY_BUTTON_B)
	check(paused and lab.menu.controls.vehicle.has_focus() and lab.menu.state.vehicle == old_vehicle, "B discards pending choice")
	tap(JOY_BUTTON_A)
	tap(JOY_BUTTON_DPAD_DOWN)
	tap(JOY_BUTTON_A)
	check(lab.menu.state.vehicle == (old_vehicle+1)%3, "A confirms highlighted vehicle")
	axis(JOY_AXIS_LEFT_Y, 1)
	axis(JOY_AXIS_LEFT_Y, 0)
	check(lab.menu.controls.passengers.has_focus(), "Stick moves focus")
	tap(JOY_BUTTON_RIGHT_SHOULDER)
	check(not lab.menu.controls.passengers.has_focus(), "RB scrolls down")
	tap(JOY_BUTTON_LEFT_SHOULDER)
	check(lab.menu.controls.passengers.has_focus(), "LB returns to same option")
	tap(JOY_BUTTON_B)
	check(paused and lab.menu.confirmation.visible and lab.menu.choices[1].has_focus(), "B asks before discarding")
	tap(JOY_BUTTON_DPAD_LEFT)
	check(lab.menu.choices[0].has_focus(), "Left selects No")
	tap(JOY_BUTTON_A)
	check(not paused and lab.menu.state.vehicle == old_vehicle, "Explicit discard restores settings")
	tap(JOY_BUTTON_START)
	var profile: int = lab.menu.state.preset
	var devices = lab.menu.assignments_panel.profile
	var old_bumpers:bool = devices.bumper_pedals
	var old_zone:float = devices.trigger_deadzone
	devices.bumper_pedals = true
	devices.trigger_deadzone = .15
	devices.changed.emit()
	check(driver.bumper_pedals and is_equal_approx(driver.trigger_zone,0.15) and lab.menu.state.preset == profile, "Independent options")
	devices.bumper_pedals = old_bumpers
	devices.trigger_deadzone = old_zone
	devices.changed.emit()
	lab.menu._cancel()
	check(lab.menu.state == original, "Direct cancel restores the original snapshot")
	tick()
	check(car.throttle == 0, "Require release after pause")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0)
	tick()
	driver.bumper_pedals = true
	button(JOY_BUTTON_RIGHT_SHOULDER, true)
	tick()
	check(car.throttle == 1, "Digital throttle")
	button(JOY_BUTTON_RIGHT_SHOULDER, false)
	button(JOY_BUTTON_LEFT_SHOULDER, true)
	tick()
	check(car.brake == 1, "Digital brake")
	driver._refresh_pad(PAD,false)
	check(car.brake == 0 and driver.pad != PAD and lab.pad == driver.pad, "Disconnect")
	button(JOY_BUTTON_LEFT_SHOULDER, false)
	lab.queue_free()
	await process_frame
	print("Gamepad checks ", checks, ", failures ", failures)
	quit(1 if failures else 0)
