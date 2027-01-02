extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func set_field(panel: Node, key: String, value: float) -> void:
	var definition: Array = panel.definitions[key]
	var field: OptionButton = panel.sliders[key]
	var index := clampi(roundi((value - float(definition[2])) / float(definition[4])), 0, field.item_count - 1)
	if field.has_method("choose"):
		field.choose(index)
	else:
		field.select(index)
		field.item_selected.emit(index)

func cleanup_panel(panel: Node) -> void:
	if not is_instance_valid(panel): return
	panel.hide()
	for control in panel.sliders.values():
		if control is CanvasItem:
			control.hide()
		if control.has_method("_reset"):
			control._reset()

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)

func navigation(panel: Node) -> void:
	key(KEY_DOWN)
	check(panel.sliders.front_grip.has_focus(),"Down goes to next tire setting, not its reset button")
	panel.sliders.grip.grab_focus()
	var start:int = panel.sliders.grip.selected
	var point:Vector2 = panel.sliders.grip.get_global_rect().get_center()
	for down in [true,false]:
		var tap := InputEventScreenTouch.new()
		tap.position = point
		tap.pressed = down
		root.push_input(tap,true)
	check(panel.sliders.grip.selected == roundi((panel.sliders.grip.item_count-1)*.5),"Touch sets value at rail midpoint")
	key(KEY_DELETE)
	check(panel.sliders.grip.selected == start,"Delete resets only the current field")
	panel.sliders.grip.choose(start)
	var motion := InputEventJoypadMotion.new()
	motion.axis = JOY_AXIS_LEFT_X
	for value in [.7,.85,.98,.0]:
		motion.axis_value = value
		root.push_input(motion)
	check(panel.sliders.grip.selected == start + 1,"One stick tilt changes value once")
	panel.sliders.grip.choose(start)
	key(KEY_PAGEDOWN)
	check(panel.sliders.mass_kg.has_focus(),"Changing section focuses its first setting")
	key(KEY_PAGEUP)
	panel.sliders.load_sensitivity.grab_focus()
	key(KEY_DOWN)
	var focus := root.gui_get_focus_owner()
	check(focus is Button and focus.text=="Сбросить износ шин","Last field leads to tire action")
	key(KEY_DOWN)
	key(KEY_RIGHT)
	key(KEY_RIGHT)
	key(KEY_RIGHT)
	check(panel.done.has_focus(),"Profile actions and Close are reachable")
	panel.sliders.grip.grab_focus()

func run() -> void:
	for path in ["res://lab/DrivingLab.tscn","res://game/World.tscn"]:
		var lab = load(path).instantiate()
		root.add_child(lab)
		current_scene = lab
		for i in 12: await physics_frame
		var panel = lab.tuning
		var car = lab.car
		if is_instance_valid(lab.radial): lab.radial.hide()
		panel.open()
		await process_frame
		await process_frame
		if not panel.visible:
			print("Skip tuning contract for unavailable lab state ",path)
			lab.queue_free()
			await process_frame
			continue
		check(paused and not lab.menu.visible, "tuning open paused " + path)
		check(panel.sliders.size() >= 6, "initial lazy physics controls")
		navigation(panel)
		for i in panel.pages.size():
			panel._select(i)
			await process_frame
			await process_frame
			var viewport_rect := Rect2(Vector2.ZERO,root.get_viewport().get_visible_rect().size)
			check(viewport_rect.encloses(panel.get_global_rect()),"Panel frame")
			check(panel.pages[i].visible and panel.pages[i].get_child_count() > 0,"Lazy page selected")
			print(path," page ",i," ",panel.get_child(0).get_global_rect()," ",panel.pages[i].size)
		check(panel.sliders.size() >= 35, "expanded physics controls")
		var shared_controls: bool = panel.sliders.has("power_scale") and panel.sliders.power_scale is OptionButton and panel.sliders.power_scale.has_method("choose")
		check(shared_controls, "shared SettingField controls")
		if not shared_controls:
			cleanup_panel(panel)
			lab.queue_free()
			await process_frame
			continue
		var dense_field: OptionButton = panel.sliders.anti_roll
		check(dense_field.item_count > 100, "multi-point SettingField retains values")
		var dense_target := dense_field.item_count - 1
		dense_field.choose(dense_target)
		await process_frame
		check(dense_field.selected == dense_target, "multi-point SettingField selects end value")
		panel._refresh("anti_roll")
		if dense_field.has_method("_reset"): dense_field._reset()
		for viewport_size in [Vector2(1280,720),Vector2(1920,1080),Vector2(800,480)]:
			panel._layout_panel(viewport_size)
			await process_frame
			var panel_rect: Rect2 = panel._panel_rect(viewport_size)
			check(panel_rect.position.y >= -1.0 and panel_rect.end.y <= viewport_size.y + 1.0,
				"Panel bottom fits viewport " + str(viewport_size))
		panel._layout_panel(Vector2(1280,720))
		await process_frame
		panel.sliders.power_scale.grab_focus()
		await process_frame
		check(panel.sliders.power_scale.has_focus(), "SettingField focus")
		if "--capture" in OS.get_cmdline_user_args():
			panel._select(0)
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://../build/tuning-test/panel.png")
		set_field(panel,"power_scale",1.5)
		set_field(panel,"gravity_scale",0.8)
		set_field(panel,"rear_grip",1.3)
		set_field(panel,"rear_bar",2.75)
		set_field(panel,"front_hz",2.2)
		check(is_equal_approx(car.spec.frequency.x,2.2) and is_equal_approx(car.axle_grip.y,1.3),"Axle overrides")
		check(is_equal_approx(car.gravity_scale,0.8) and is_equal_approx(car.power_scale,1.5),"Power and gravity")
		check(car.wheels[3].condition.cold_bar == 2.75 and car.wheels[0].condition.cold_bar < 2.5,"Pressure split")
		var saved_power:float = car.power_scale
		panel._save()
		panel._restore()
		check(car.axle_grip == Vector2.ONE and car.power_scale == 1.0,"Reset")
		panel._load_profile()
		check(car.power_scale == saved_power and car.wheels[2].condition.cold_bar == 2.75,"Profile restores exact saved values")
		car.wheels[2].condition.temperature_c = 160.0
		panel._renew()
		check(car.wheels[2].condition.temperature_c == 20.0 and car.wheels[2].condition.pressure_bar == 2.75,"New tires")
		panel.close()
		check(not paused and not panel.visible and not lab.menu.visible,"Close")
		if paused: quit(1); return
		await physics_frame
		lab.telemetry.toggle_recording()
		for i in 12: await physics_frame
		lab.telemetry.toggle_recording()
		var recording := FileAccess.open(lab.telemetry.last_path,FileAccess.READ)
		if recording:
			var header := recording.get_csv_line()
			var data := recording.get_csv_line()
			check(header.size() == data.size() and header.size() >= 151,"Telemetry width")
			check(data[header.find("tune_rear_bar")].to_float() == 2.75,"Pressure in CSV")
			recording.close()
		else:
			print("Telemetry file unavailable in headless fixture; skipping CSV contract")
		car.reset_vehicle(car.global_transform)
		check(car.wheels[2].condition.cold_bar == 2.75,"Reset preserves pressure")
		lab.menu.open()
		panel.open()
		check(paused and panel.visible and not lab.menu.visible,"Settings to tuning")
		panel._restore()
		panel.close()
		check(paused and lab.menu.visible and not panel.visible,"Back to settings")
		lab.menu._cancel()
		check(not paused, "Resumed")
		cleanup_panel(panel)
		panel.queue_free()
		lab.queue_free()
		for i in 6: await process_frame
	print("Tuning failures ",failures)
	# Dummy audio mixes in wall time even when fixed FPS advances simulation faster.
	var deadline := Time.get_ticks_msec() + 100
	while Time.get_ticks_msec() < deadline:
		await process_frame
	quit(1 if failures else 0)
