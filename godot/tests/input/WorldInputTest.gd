extends SceneTree
## Use a separate user data directory. This exercises migration from a saved profile.

var failures := 0
var attacks := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func button(index: int, pressed: bool = true) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = index
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func axis(index: int, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = index
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func mouse_button(index: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func mouse_motion() -> void:
	var event := InputEventMouseMotion.new()
	event.relative = Vector2(32.0, -4.0)
	event.screen_relative = event.relative
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func run() -> void:
	# Override the profile path so the test cannot write to the user's controls.cfg.
	var profile = root.get_node("ControlProfile")
	profile.storage_path = "user://qa-world-input.cfg"
	var old := ConfigFile.new()
	old.set_value("gamepad", "reset", {"kind":"button", "button":JOY_BUTTON_LEFT_STICK})
	old.set_value("gamepad", "camera", {"kind":"button", "button":JOY_BUTTON_BACK})
	old.set_value("gamepad", "interact", {"kind":"button", "button":JOY_BUTTON_Y})
	old.set_value("gamepad", "map", {"kind":"button", "button":JOY_BUTTON_B})
	var old_path := "user://world_input_legacy_test.cfg"
	check(old.save(old_path) == OK, "Write legacy fixture")
	profile.reset_defaults(false)
	profile.load_profile(old_path)
	check(profile.pad.reset.button == JOY_BUTTON_B and profile.pad.horn.button == JOY_BUTTON_LEFT_STICK,
		"Legacy LS reset migrates to B while LS becomes the horn")
	check(profile.pad.camera.is_empty() and profile.pad.interact.button == JOY_BUTTON_Y,
		"Remove the legacy Back camera duplicate and retain interaction")
	check(profile.pad.map == profile.DEFAULT_PAD.map, "Map must not shadow B reset")
	DirAccess.remove_absolute(old_path)

	var world = preload("res://game/World.tscn").instantiate()
	root.add_child(world)
	current_scene = world
	world.driver.select_pad(0)
	world.player.attack_started.connect(func(_mode: int): attacks += 1)
	for i in 45: await process_frame

	button(JOY_BUTTON_B)
	button(JOY_BUTTON_B, false)
	check(not world.radial.visible and not world.modal, "B does not open the map wheel on foot")
	if world.radial.visible: world.radial.close()
	button(JOY_BUTTON_DPAD_DOWN)
	button(JOY_BUTTON_DPAD_DOWN, false)
	check(world.radial.visible and world.radial.page == 6, "D-pad down opens map picker")
	button(JOY_BUTTON_B)
	button(JOY_BUTTON_B,false)
	check(not world.radial.visible and not world.modal, "Back from direct map shortcut returns to gameplay")
	if world.radial.visible: world.radial.close()
	button(JOY_BUTTON_BACK)
	button(JOY_BUTTON_BACK, false)
	check(world.radial.visible and world.radial.page == -1, "View opens radial menu")
	check(not world.radial.items.has("car") and world.radial.items.has("locate"), "Walking wheel offers locator instead of car controls")
	world.radial.choose(world.radial.items.find("environment"))
	world.radial.choose(world.radial.items.find("more"))
	button(JOY_BUTTON_B)
	button(JOY_BUTTON_B,false)
	check(world.radial.visible and world.radial.page == 4, "Back from extra weather returns to weather")
	world.radial.back()
	button(JOY_BUTTON_B)
	button(JOY_BUTTON_B, false)
	check(not world.radial.visible, "B closes radial menu")
	# The player waits for neutral after a modal closes.
	for i in 4: await process_frame
	button(JOY_BUTTON_LEFT_STICK)
	button(JOY_BUTTON_LEFT_STICK, false)
	check(not world.resetting and not world._horn, "LS does not reset or honk on foot")
	button(JOY_BUTTON_X)
	button(JOY_BUTTON_X, false)
	check(world.controls.weapon_mode == 1, "X selects the next weapon")
	axis(JOY_AXIS_TRIGGER_LEFT, 0.9)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.9)
	for i in 5: await process_frame
	check(world.player._aim and attacks == 1, "LT aims and an RT press attacks")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.8)
	for i in 40: await process_frame
	check(attacks == 1, "Holding RT only sends one attack")
	axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await process_frame
	await process_frame
	check(not world.player._aim, "Releasing LT releases aim")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.9)
	for i in 6: await process_frame
	check(attacks == 2, "RT is armed again after release")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)

	var stick_yaw: float = world.player._target_yaw
	axis(JOY_AXIS_LEFT_Y, -0.5)
	axis(JOY_AXIS_RIGHT_X, 0.6)
	for i in 4: await process_frame
	check(world.player._move.y < 0.0, "Left stick sends analog movement")
	check(not is_equal_approx(world.player._target_yaw, stick_yaw), "Right stick orbits on foot")
	axis(JOY_AXIS_LEFT_Y, 0.0)
	axis(JOY_AXIS_RIGHT_X, 0.0)
	for i in 3: await process_frame
	button(JOY_BUTTON_A)
	check(world.controls.jump_edge and world.controls._jump_pad_held, "A sends jump and held intent")
	button(JOY_BUTTON_A, false)
	check(not world.controls._jump_pad_held, "Releasing A clears held intent")
	for i in 65: await process_frame

	if DisplayServer.get_name() != "headless":
		var yaw: float = world.player._target_yaw
		mouse_motion()
		for i in 4: await process_frame
		check(not is_equal_approx(world.player._target_yaw, yaw), "Mouse looks without holding a button")
		mouse_button(MOUSE_BUTTON_RIGHT, true)
		check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "RMB releases the cursor")
		yaw = world.player._target_yaw
		mouse_motion()
		mouse_button(MOUSE_BUTTON_LEFT, true)
		mouse_button(MOUSE_BUTTON_LEFT, false)
		check(not world.controls.attack_edge, "Cursor click does not queue an attack")
		for i in 4: await process_frame
		check(is_equal_approx(world.player._target_yaw, yaw) and attacks == 2, "Cursor mode suppresses look and attack")
		mouse_button(MOUSE_BUTTON_RIGHT, false)
		check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "Releasing RMB restores look")
		mouse_button(MOUSE_BUTTON_LEFT, true)
		mouse_button(MOUSE_BUTTON_LEFT, false)
		for i in 5: await process_frame
		check(attacks == 3, "Captured mouse click attacks")

	button(JOY_BUTTON_Y)
	button(JOY_BUTTON_Y, false)
	for i in 360:
		if world.session.state == "drive": break
		await process_frame
	check(world.session.state == "drive", "Y enters the Sport")
	if world.session.state == "drive":
		button(JOY_BUTTON_Y)
		world.open_pause()
		button(JOY_BUTTON_Y,false)
		world._resume()
		check(world.hud._exit_pointer == world.hud.EXIT_NONE and not world._exit_hold_active,"Pausing cancels pending exit")
		world.driver.select_pad(-1)
		world.driver.select_pad(0)
		button(JOY_BUTTON_Y)
		world.driver.select_pad(-1)
		button(JOY_BUTTON_Y,false)
		check(world.session.state == "drive" and world.hud._exit_pointer == world.hud.EXIT_NONE,"Disconnect while holding exit keeps driver in car")
		world.driver.select_pad(0)
		button(JOY_BUTTON_B)
		button(JOY_BUTTON_B,false)
		check(not world.radial.visible and not world.resetting, "Short B in car neither opens map nor resets")
		if world.radial.visible: world.radial.close()
		var view: int = world.camera_mode
		var shortcut := InputEventKey.new()
		shortcut.pressed = true
		if not world.car.engine_running: world.ignition()
		if not world.car.manual: world.gearbox()
		var before:int = world.car.gear
		profile.set_pad_button("shift_up",JOY_BUTTON_PADDLE1)
		profile.set_pad_button("shift_down",JOY_BUTTON_PADDLE2)
		button(JOY_BUTTON_PADDLE1)
		button(JOY_BUTTON_PADDLE1,false)
		check(world.car.gear == before+1,"Paddle shifts up")
		button(JOY_BUTTON_PADDLE2)
		button(JOY_BUTTON_PADDLE2,false)
		check(world.car.gear == before,"Paddle shifts down")
		button(JOY_BUTTON_RIGHT_SHOULDER)
		button(JOY_BUTTON_RIGHT_SHOULDER,false)
		check(world.car.gear == before,"Old bumper no longer shifts")
		profile.pad.erase("shift_up")
		profile.pad.erase("shift_down")
		profile.bumper_pedals = true
		check(profile.driving_button(JOY_BUTTON_DPAD_RIGHT,true)=="shift_up" and profile.driving_button(JOY_BUTTON_DPAD_RIGHT,false)=="signal_right","Bumper pedal layout")
		profile.bumper_pedals = false
		world.gearbox()
		shortcut.physical_keycode = KEY_V
		var wipers:int = world.menu.state.wipers
		root.push_input(shortcut,true)
		check(world.menu.state.wipers != wipers and world.camera_mode == view, "V operates wipers only")
		shortcut.physical_keycode = KEY_C
		root.push_input(shortcut,true)
		check(world.camera_mode != view, "C switches view")
		view = world.camera_mode
		shortcut.physical_keycode = KEY_F3
		root.push_input(shortcut,true)
		check(world.telemetry.level == 1, "F3 opens dynamics")
		profile.keys.telemetry_panel = KEY_F8
		root.push_input(shortcut,true)
		check(world.telemetry.level == 1, "Old telemetry shortcut stays inactive after remap")
		shortcut.physical_keycode = KEY_F8
		root.push_input(shortcut,true)
		check(world.telemetry.level == 2, "Custom telemetry shortcut opens wheels")
		profile.keys.telemetry_panel = KEY_F3
		button(JOY_BUTTON_RIGHT_STICK)
		button(JOY_BUTTON_RIGHT_STICK, false)
		check(world.camera_mode != view, "RS switches the driving view")
		button(JOY_BUTTON_LEFT_STICK)
		button(JOY_BUTTON_LEFT_STICK, false)
		check(world._horn != null and world._horn.playing and not world.resetting, "LS plays the horn")
		if DisplayServer.get_name() != "headless":
			var orbit: Vector2 = world.orbit
			mouse_motion()
			check(world.orbit != orbit, "Mouse works while driving without holding a button")
	world.vehicle_audio.bind_vehicle(null)
	world.queue_free()
	await process_frame
	# Fixed-fps tests can finish before the audio thread consumes stop().
	var deadline := Time.get_ticks_msec() + 120
	while Time.get_ticks_msec() < deadline:
		OS.delay_msec(4)
		await process_frame
	print("World input failures ", failures)
	quit(1 if failures else 0)
