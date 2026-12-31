extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)

func run() -> void:
	for path in ["res://lab/DrivingLab.tscn","res://game/World.tscn"]:
		var lab = load(path).instantiate()
		root.add_child(lab)
		current_scene = lab
		for i in 12: await physics_frame
		var panel = lab.tuning
		var car = lab.car
		key(KEY_F6)
		await process_frame
		await process_frame
		check(paused and panel.visible and not lab.menu.visible, "F6 paused " + path)
		check(panel.sliders.size() >= 35, "expanded physics controls")
		for i in panel.pages.size():
			panel._select(i)
			await process_frame
			await process_frame
			check(panel.get_global_rect().encloses(panel.get_child(0).get_global_rect()),"Fits viewport")
			check(panel.pages[i].visible and panel.pages[i].size.y >= 240,"Page height")
			print(path," page ",i," ",panel.get_child(0).get_global_rect()," ",panel.pages[i].size)
		if "--capture" in OS.get_cmdline_user_args():
			panel._select(0)
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://../build/tuning-test/panel.png")
		panel.sliders.power_scale.value = 1.5
		panel.sliders.gravity_scale.value = 0.8
		panel.sliders.rear_grip.value = 1.3
		panel.sliders.rear_bar.value = 2.75
		panel.sliders.front_hz.value = 2.2
		check(is_equal_approx(car.spec.frequency.x,2.2) and is_equal_approx(car.axle_grip.y,1.3),"Axle overrides")
		check(is_equal_approx(car.gravity_scale,0.8) and car.power_scale == 1.5,"Power and gravity")
		check(car.wheels[3].condition.cold_bar == 2.75 and car.wheels[0].condition.cold_bar < 2.5,"Pressure split")
		panel._save()
		panel._restore()
		check(car.axle_grip == Vector2.ONE and car.power_scale == 1.0,"Reset")
		panel._load_profile()
		check(car.power_scale == 1.5 and car.wheels[2].condition.cold_bar == 2.75,"Profile")
		car.wheels[2].condition.temperature_c = 160.0
		panel._renew()
		check(car.wheels[2].condition.temperature_c == 20.0 and car.wheels[2].condition.pressure_bar == 2.75,"New tires")
		key(KEY_ESCAPE)
		check(not paused and not panel.visible and not lab.menu.visible,"Close")
		if paused: quit(1); return
		await physics_frame
		lab.telemetry.toggle_recording()
		for i in 12: await physics_frame
		lab.telemetry.toggle_recording()
		var recording := FileAccess.open(lab.telemetry.last_path,FileAccess.READ)
		var header := recording.get_csv_line()
		var data := recording.get_csv_line()
		check(header.size() == data.size() and header.size() >= 151,"Telemetry width")
		check(data[header.find("tune_rear_bar")].to_float() == 2.75,"Pressure in CSV")
		recording.close()
		car.reset_vehicle(car.global_transform)
		check(car.wheels[2].condition.cold_bar == 2.75,"Reset preserves pressure")
		lab.menu.open()
		key(KEY_F6)
		check(paused and panel.visible and not lab.menu.visible,"Settings to tuning")
		panel._restore()
		key(KEY_F6)
		check(paused and lab.menu.visible and not panel.visible,"Back to settings")
		lab.menu._cancel()
		check(not paused, "Resumed")
		lab.queue_free()
		await process_frame
		await process_frame
	print("Tuning failures ",failures)
	# Dummy audio mixes in wall time even when fixed FPS advances simulation faster.
	var deadline := Time.get_ticks_msec() + 100
	while Time.get_ticks_msec() < deadline:
		await process_frame
	quit(int(failures != 0))
