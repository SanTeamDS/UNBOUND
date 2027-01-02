extends SceneTree

const PauseMenu := preload("res://game/ui/shell/PauseMenu.gd")

var _failures := 0
var _requests: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var menu := PauseMenu.new()
	root.add_child(menu)
	menu.resume_requested.connect(func() -> void: _requests.append("resume"))
	menu.settings_requested.connect(func() -> void: _requests.append("settings"))
	menu.maps_requested.connect(func() -> void: _requests.append("maps"))
	menu.home_requested.connect(func() -> void: _requests.append("home"))
	var resume := menu.find_child("Resume", true, false) as Button
	var settings := menu.find_child("Settings", true, false) as Button
	var maps := menu.find_child("Maps", true, false) as Button
	var home := menu.find_child("Home", true, false) as Button
	var stay := menu.find_child("Stay", true, false) as Button
	var leave := menu.find_child("Leave", true, false) as Button

	_check(not menu.visible and not menu.can_process(), "The closed overlay starts hidden and inactive")
	paused = true
	quit_on_go_back = true
	menu.open(&"gamepad")
	await process_frame
	_check(menu.can_process() and resume.has_focus() and not quit_on_go_back,
		"The paused overlay opens with Continue focused and owns Android Back")

	_key(KEY_DOWN)
	_check(settings.has_focus(), "Down selects Settings")
	_key(KEY_ENTER)
	_check(_requests == ["settings"], "Enter requests Settings exactly once")

	menu.stats.sample(300, false, Vector3(3, 10, 4))
	menu.stats.sample(600, true, Vector3(20, 0, 0))
	_check(menu.stats.foot_meters == 1500 and menu.stats.drive_meters == 12000 and menu.stats.peak_kmh == 72, "Horizontal distances and top speed")
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	var report := menu._statistics
	_check(report.visible and report.back.has_focus() and paused, "Statistics opens in pause")
	if DisplayServer.get_name() != "headless":
		for i in 32: await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("user://statistics.png")
	_pad(JOY_BUTTON_B)
	_check(not report.visible and menu._stats_button.has_focus(), "B restores Statistics focus")
	_pad(JOY_BUTTON_A)
	var point := report.back.get_global_transform_with_canvas() * (report.back.size / 2.0)
	_touch(point, true)
	_touch(point, false)
	_check(not report.visible and menu._stats_button.has_focus(), "Touch returns to pause")

	var maps_point := maps.get_global_transform_with_canvas() * (maps.size / 2.0)
	_mouse(maps_point, true, InputEvent.DEVICE_ID_EMULATION)
	_touch(maps_point, true)
	_mouse(maps_point, false, InputEvent.DEVICE_ID_EMULATION)
	_touch(maps_point, false)
	_check(_requests == ["settings", "maps"], "A tap and its emulated press request Maps once")

	var home_point := home.get_global_transform_with_canvas() * (home.size / 2.0)
	var motion := InputEventMouseMotion.new()
	motion.position = home_point
	motion.global_position = home_point
	root.push_input(motion, true)
	_mouse(home_point, true)
	_mouse(home_point, false)
	_check(stay.has_focus() and _requests == ["settings", "maps"],
		"Clicking Main menu opens the confirmation with Stay focused")
	_key(KEY_ENTER)
	_check(home.has_focus() and not leave.is_visible_in_tree() and _requests.size() == 2,
		"Accept on Stay dismisses the confirmation and restores focus")

	_pad(JOY_BUTTON_A)
	_check(stay.has_focus(), "Gamepad A opens the same confirmation")
	_pad(JOY_BUTTON_B)
	_check(home.has_focus() and _requests.size() == 2, "Gamepad B cancels only the confirmation")
	await process_frame
	_pad(JOY_BUTTON_A)
	_pad(JOY_BUTTON_DPAD_DOWN)
	_check(leave.has_focus(), "The gamepad can select the explicit confirmation action")
	_pad(JOY_BUTTON_A)
	_check(_requests == ["settings", "maps", "home"], "Only explicit confirmation requests Main menu")

	menu.close()
	_key(KEY_ESCAPE)
	_check(quit_on_go_back and paused and not menu.visible and _requests.size() == 3,
		"Closing restores Back handling and leaves pause ownership with the caller")
	menu.open()
	await process_frame
	_check(resume.has_focus(), "Reopening discards the old confirmation and focuses Continue")
	_pad(JOY_BUTTON_START)
	_key(KEY_ESCAPE)
	_check(_requests == ["settings", "maps", "home", "resume", "resume"],
		"Start and Escape each request Continue from the main page")
	menu.close()
	menu.open(&"touch", true)
	_check(settings.has_focus(), "Returning from Settings restores focus to its action")
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	_check(_requests == ["settings", "maps", "home", "resume", "resume", "resume"],
		"Android Back requests Continue from the main page")
	menu.close()
	menu.open(&"touch", false, true)
	_check(maps.has_focus(), "Returning from the map picker restores focus to its action")
	menu.close()
	menu.queue_free()
	paused = false
	if _failures == 0:
		print("PASS PauseMenuTest")
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	_push_pair(event)


func _pad(button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	_push_pair(event)


func _push_pair(event: InputEvent) -> void:
	event.pressed = true
	root.push_input(event, true)
	var release := event.duplicate() as InputEvent
	release.pressed = false
	root.push_input(release, true)


func _mouse(position: Vector2, pressed: bool, device := 0) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = position
	event.global_position = position
	event.pressed = pressed
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	event.device = device
	root.push_input(event, true)


func _touch(position: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 3
	event.position = position
	event.pressed = pressed
	root.push_input(event, true)
