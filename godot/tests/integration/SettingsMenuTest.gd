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
	# From vehicle to lighting, then effects.
	for i in 3: pad(JOY_BUTTON_RIGHT_SHOULDER)
	key(KEY_ENTER)
	key(KEY_DOWN if menu.state.night == 0 else KEY_UP)
	key(KEY_ENTER)
	pad(JOY_BUTTON_RIGHT_SHOULDER)
	key(KEY_ENTER)
	key(KEY_DOWN)
	key(KEY_ENTER)

func run() -> void:
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	var lab := LAB.instantiate()
	root.add_child(lab)
	current_scene = lab
	menu = lab.menu
	await process_frame
	key(KEY_ESCAPE)
	await process_frame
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
	pad(JOY_BUTTON_RIGHT_SHOULDER)
	preview()
	check(lab.headlights != lights and lab.road_water != water, "Lights and wetness preview")
	var draft: Dictionary = menu.state.duplicate()
	key(KEY_ESCAPE)
	key(KEY_ESCAPE,true)
	check(menu.confirmation.visible and menu.choices[2].has_focus(), "Escape echo keeps safe focus")
	key(KEY_ENTER)
	check(paused and menu.state == draft and menu.controls.weather.has_focus(), "Continue keeps preview and focus")
	pad(JOY_BUTTON_B,true)
	check(menu.confirmation.visible, "Held B does not dismiss confirmation")
	key(KEY_UP)
	key(KEY_ENTER)
	check(not paused and menu.state == original and lab.headlights == lights and lab.road_water == water, "Discard restores lights and wetness")
	key(KEY_ESCAPE)
	preview()
	pad(JOY_BUTTON_Y)
	key(KEY_ESCAPE)
	check(menu.confirmation.visible and menu.comparing, "Before view protects hidden changes")
	key(KEY_ESCAPE)
	pad(JOY_BUTTON_Y)
	await process_frame
	await process_frame
	click(menu.pad_rows[menu.pad_rows.size()-2].get_global_rect().get_center())
	check(menu.confirmation.visible, "Footer asks before exit")
	key(KEY_DOWN)
	key(KEY_ENTER)
	check(not paused and menu.state == draft, "Apply exits")
	if paused: menu._cancel()
	key(KEY_ESCAPE)
	check(not menu.confirmation.visible, "Confirmation stays closed on reopen")
	for i in 4: key(KEY_DOWN)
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
