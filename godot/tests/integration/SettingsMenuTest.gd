extends SceneTree

# Run with isolated APPDATA or XDG_DATA_HOME. This test saves a real profile.
const LAB := preload("res://lab/DrivingLab.tscn")
var failed := 0
var menu: Control

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok: failed += 1

func key(code: Key, echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.echo = echo
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)

func pad(button: JoyButton, repeat := false) -> void:
	var event := InputEventJoypadButton.new()
	event.device = maxi(menu.lab.pad, 0)
	event.button_index = button
	event.pressed = true
	root.push_input(event)
	if repeat: root.push_input(event)
	event.pressed = false
	root.push_input(event)

func click(pos: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.position = pos
	event.global_position = pos
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)

func preview() -> void:
	# Both settings live on one scrolling graphics page.
	for i in 2: pad(JOY_BUTTON_RIGHT_SHOULDER)
	menu.controls.scale.grab_focus()
	for i in menu.CATEGORIES["Графика"].size():
		if menu.controls.night.has_focus(): break
		key(KEY_DOWN)
	key(KEY_ENTER)
	key(KEY_DOWN if menu.state.night == 0 else KEY_UP)
	key(KEY_ENTER)
	for i in menu.CATEGORIES["Графика"].size():
		if menu.controls.weather.has_focus(): break
		key(KEY_DOWN)
	key(KEY_ENTER)
	key(KEY_DOWN)
	key(KEY_ENTER)

func run() -> void:
	root.get_node("ControlProfile").storage_path = "user://qa-settings-menu.cfg"
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	var lab := LAB.instantiate()
	root.add_child(lab)
	current_scene = lab
	menu = lab.menu
	await process_frame
	key(KEY_ESCAPE)
	await process_frame
	await process_frame
	menu._section(menu.CATEGORIES.keys().find("Управление"))
	await process_frame
	var editor = menu.assignments_panel
	menu.device_buttons[0].pressed.emit()
	var profile = editor.profile
	var old_key: int = profile.keys.accelerate
	var old_pad: Dictionary = profile.pad.brake.duplicate()
	var old_touch: Dictionary = profile.touch.jump.duplicate()
	editor._capture_key("accelerate")
	key(KEY_J)
	check(profile.keys.accelerate == KEY_J and not menu.sheet.visible, "Capture keyboard in modal editor")
	editor._set_mode(2)
	editor._capture_gamepad("brake")
	key(KEY_F)
	check(editor.capture_action == "brake", "Ignore keys during pad capture")
	pad(JOY_BUTTON_A)
	check(profile.pad.brake.get("button",-1) == JOY_BUTTON_A, "Capture pad before UI accept")
	editor._set_mode(0)
	editor._edit_touch("jump")
	editor.body.get_child(1).get_child(1).value = .42
	editor.body.get_child(5).pressed.emit()
	profile.reset_defaults(false)
	profile.load_profile()
	check(is_equal_approx(profile.touch.jump.position.x,.42) and profile.keys.accelerate == KEY_J and profile.pad.brake.get("button",-1)==JOY_BUTTON_A,"Reload device settings")
	profile.keys.accelerate = old_key
	profile.pad.brake = old_pad
	profile.touch.jump = old_touch
	profile.save_profile()
	key(KEY_ESCAPE)
	check(menu.sheet.visible and not editor.visible,"Escape returns to settings")
	menu._section(menu.CATEGORIES.size()-1)
	menu.preset.grab_focus()
	await process_frame
	var original: Dictionary = menu.state.duplicate()
	var water: float = lab.road_water
	var lights: bool = lab.headlights
	var field: Rect2 = menu.preset.get_global_rect()
	click(field.get_center())
	await process_frame
	check(menu.editing == menu.preset and not menu.preset.get_popup().visible, "Mouse opens only shared list")
	var popup: Rect2 = menu.items.get_global_rect()
	check(absf(popup.position.x-field.position.x)<2 and absf(popup.position.y-field.end.y)<5, "List anchored below preset")
	pad(JOY_BUTTON_DPAD_DOWN)
	key(KEY_ESCAPE)
	check(menu.preset.has_focus() and menu.state == original, "Esc cancels mixed-device preset browsing")
	if not menu.visible or menu.preset.get_popup().visible:
		quit(1)
		return
	pad(JOY_BUTTON_LEFT_SHOULDER)
	await process_frame
	await process_frame
	key(KEY_ENTER)
	var stick := InputEventJoypadMotion.new()
	stick.device = maxi(lab.pad,0)
	stick.axis = JOY_AXIS_LEFT_Y
	stick.axis_value = 1.0
	root.push_input(stick)
	stick.axis_value = 0.0
	root.push_input(stick)
	check(menu.items.get_selected_items().has((original.engine_volume+1)%11), "Stick moves highlight")
	for i in 10-original.engine_volume: key(KEY_DOWN)
	key(KEY_UP)
	await process_frame
	check(menu.items.get_v_scroll_bar().value > 0 and menu.get_global_rect().encloses(menu.items.get_global_rect()) and menu.state == original, "Long list scrolls inside viewport without applying")
	pad(JOY_BUTTON_B,true)
	check(menu.visible and not menu.picker.visible and menu.controls.engine_volume.has_focus(), "Held B closes one layer")
	var volume_step := -1 if original.engine_volume == 10 else 1
	key(KEY_RIGHT if volume_step == 1 else KEY_LEFT)
	check(menu.state.engine_volume == original.engine_volume + volume_step and not menu.picker.visible, "Arrow changes volume immediately")
	key(KEY_LEFT if volume_step == 1 else KEY_RIGHT)
	check(menu.state == original, "Reverse arrow restores volume")
	pad(JOY_BUTTON_RIGHT_SHOULDER)
	preview()
	check(lab.headlights != lights and lab.road_water != water, "Lights and wetness preview")
	var draft: Dictionary = menu.state.duplicate()
	key(KEY_ESCAPE)
	key(KEY_ESCAPE,true)
	check(menu.confirmation.visible and menu.choices.size() == 2 and menu.choices[1].has_focus(), "Escape echo keeps Yes focused")
	check(menu.choices[0].text == "Нет" and menu.choices[1].text == "Да", "Confirmation matches discard and save actions")
	key(KEY_ESCAPE)
	check(paused and not menu.confirmation.visible and menu.state == draft and menu.controls.weather.has_focus(), "Escape keeps preview and focus")
	pad(JOY_BUTTON_B,true)
	check(menu.confirmation.visible and menu.choices[1].has_focus(), "Held B does not dismiss confirmation")
	key(KEY_LEFT)
	check(menu.choices[0].has_focus(), "Left selects No")
	key(KEY_ENTER)
	check(not paused and menu.state == original and lab.headlights == lights and lab.road_water == water, "Discard restores lights and wetness")
	key(KEY_ESCAPE)
	preview()
	pad(JOY_BUTTON_Y)
	check(menu.comparing and menu.preview.before,"Y opens reference")
	pad(JOY_BUTTON_A)
	check(menu.comparing and not menu.preview.before and menu.state==draft,"A shows draft without leaving comparison")
	pad(JOY_BUTTON_A)
	key(KEY_ESCAPE)
	check(not menu.confirmation.visible and not menu.comparing and menu.state==draft, "Escape leaves comparison and keeps changes")
	await process_frame
	await process_frame
	click(menu.pad_rows[menu.pad_rows.size()-2].get_global_rect().get_center())
	check(menu.confirmation.visible and menu.choices[1].has_focus(), "Footer asks before exit")
	pad(JOY_BUTTON_A)
	check(not paused and menu.state == draft, "A saves and exits")
	if paused: menu._cancel()
	key(KEY_ESCAPE)
	check(not menu.confirmation.visible, "Confirmation stays closed on reopen")
	for i in menu.CATEGORIES["Автомобиль"].find("drive")+1: key(KEY_DOWN)
	key(KEY_ENTER)
	await process_frame
	await process_frame
	popup = menu.items.get_global_rect()
	check(menu.editing == menu.controls.drive and popup.end.y <= menu.controls.drive.global_position.y and not popup.intersects(menu.info.get_global_rect()), "Drive list opens above field and leaves description visible")
	check(menu.items.get_theme_stylebox("panel").bg_color.a == 1.0, "Opaque list background")
	key(KEY_ESCAPE)
	pad(JOY_BUTTON_RIGHT_SHOULDER)
	await process_frame
	await process_frame
	for i in 9:
		if menu.controls.fov.has_focus(): break
		key(KEY_DOWN)
	key(KEY_ENTER)
	await process_frame
	popup = menu.items.get_global_rect()
	check(menu.editing == menu.controls.fov and popup.end.y <= menu.controls.fov.global_position.y and menu.get_global_rect().encloses(popup), "Bottom field opens upwards")
	var target := 1 if original.fov == 0 else 0
	click(popup.position + menu.items.get_item_rect(target).get_center())
	check(menu.state.fov == target and not menu.picker.visible, "Mouse confirms keyboard list")
	menu._cancel()
	lab.queue_free()
	await process_frame
	await process_frame
	lab = LAB.instantiate()
	root.add_child(lab)
	current_scene = lab
	check(lab.menu.state.weather == draft.weather and lab.menu.state.night == draft.night, "New lab reads saved weather and light")
	lab.queue_free()
	await process_frame
	# Allow the audio server to release the rain preview.
	OS.delay_msec(350)
	await process_frame
	quit(failed)
