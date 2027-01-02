extends SceneTree

var failed := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	if not ok: failed += 1

func run() -> void:
	var world := preload("res://game/World.tscn").instantiate()
	root.add_child(world)
	current_scene = world
	for i in 6: await process_frame
	var m = world.menu
	var ui = world.controls
	var legacy := ConfigFile.new()
	legacy.set_value("lab","version",2)
	legacy.set_value("lab","sens",3)
	m._restore(legacy)
	check(m.state.pad_sens == 3 and m.state.touch_sens == 3,"Old look speed retained")
	var preset: int = m.state.preset
	m._change(0,"sens")
	m._change(4,"touch_sens")
	m._change(5,"pad_sens")
	check(m.state.preset == preset and world.pad_sensitivity == 2.0,"Independent gamepad setting keeps graphics preset")
	world.driver.select_pad(-1)
	ui.sample_controls()
	ui.roles[3] = "look"
	ui.handle_drag(3,Vector2.ZERO,Vector2(12,0))
	ui.roles.erase(3)
	check(ui.sample_controls().look_delta == Vector2(18,0),"Touch camera speed")
	var motion := InputEventMouseMotion.new()
	motion.screen_relative = Vector2(12,0)
	if DisplayServer.get_name() == "headless":
		# Headless has no captured cursor. Exercise the same scaling as World._mouse_input.
		ui._add_look(motion.screen_relative, true)
	else:
		world._sync_mouse_mode()
		world._mouse_input(motion)
	check(ui.sample_controls().look_delta == Vector2(6,0),"Mouse camera speed")
	world.driver.select_pad(9)
	ui.sample_controls()
	var axis := InputEventJoypadMotion.new()
	axis.device = 9
	axis.axis = JOY_AXIS_RIGHT_X
	axis.axis_value = 1.0
	Input.parse_input_event(axis)
	Input.flush_buffered_events()
	var fast: float = ui.sample_controls().look_delta.x
	m._change(2,"pad_sens")
	var normal: float = ui.sample_controls().look_delta.x
	check(normal > 0 and is_equal_approx(fast,normal*2.0),"Right stick changes independently")
	axis = axis.duplicate()
	axis.axis_value = 0.0
	Input.parse_input_event(axis)
	Input.flush_buffered_events()
	m.open()
	m._section(m.CATEGORIES.keys().find("Управление"))
	var bindings = ui.bindings
	m.device_buttons[0].pressed.emit()
	bindings.buttons.jump.grab_focus()
	bindings.buttons.jump.pressed.emit()
	var press := InputEventKey.new()
	press.physical_keycode = KEY_F
	press.pressed = true
	root.push_input(press)
	check(bindings.keys.jump==KEY_F and bindings.keys.attack==KEY_SPACE,"Conflicting actions swap keys")
	m.assignments_panel.back_button.pressed.emit()
	var saved = m._config()
	m._request_exit()
	check(m.confirmation.visible,"Key edits require confirmation")
	m._cancel()
	check(bindings.keys==bindings.DEFAULTS,"Discard restores keyboard")
	bindings.restore(saved)
	ui._input(press.duplicate())
	check(ui.sample_controls().jump_pressed,"Restored jump key works in gameplay")
	var profile = world.control_profile
	profile.storage_path = "user://qa-input-edit.cfg"
	profile.reset_defaults()
	m.open()
	profile.set_pad_button("shift_up",JOY_BUTTON_PADDLE1)
	profile.set_key("horn",KEY_J)
	profile.mouse_sensitivity = 2.25
	profile.save_profile()
	m._request_exit()
	check(m.confirmation.visible and m.choices.back().has_focus(),"Device-only changes ask to save with Yes focused")
	var disk := ConfigFile.new()
	disk.load(profile.storage_path)
	check(disk.get_value("keyboard","horn")==KEY_G,"Preview does not overwrite disk")
	m.choices[0].pressed.emit()
	check(profile.keys.horn==KEY_G and profile.mouse_sensitivity==1 and not profile.pad.has("shift_up"),"No restores controller, keyboard and sensitivity")
	m.open()
	profile.set_pad_button("shift_up",JOY_BUTTON_PADDLE1)
	profile.set_key("horn",KEY_J)
	m._request_exit()
	m.choices.back().pressed.emit()
	profile.reset_defaults(false)
	profile.load_profile()
	check(profile.keys.horn==KEY_J and profile.driving_button(JOY_BUTTON_PADDLE1,true)=="shift_up","Yes survives reload")
	world.vehicle_audio.bind_vehicle(null)
	world.queue_free()
	await process_frame
	await process_frame
	quit(1 if failed else 0)
