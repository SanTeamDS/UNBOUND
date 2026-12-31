extends SceneTree
## Only run inside a disposable, isolated user profile.
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok: failures += 1

func settle() -> void:
	for i in 45: await process_frame

func run() -> void:
	if not "--isolated-profile" in OS.get_cmdline_user_args():
		printerr("Requires separate user data and --isolated-profile")
		quit(2)
		return
	change_scene_to_file("res://game/World.tscn")
	await scene_changed
	await settle()
	var w = current_scene
	check(not w.rc12_physics, "Default A")
	w.select_map(2)
	await settle()
	w.menu.open()
	w.menu._change(1,"physics_model")
	w.menu._cancel()
	check(not w.rc12_physics and w.menu.state.physics_model == 0,"Discard B")
	w.menu.open()
	w.menu._change(1,"camera_model")
	w.menu._save()
	await settle()
	check(current_scene == w and w.rig.rc12 and not w.rc12_physics, "Camera only keeps scene")
	for variant in [1,0]:
		w.open_pause()
		w._pause_settings()
		w.menu._change(variant,"physics_model")
		w.menu._change(1-variant,"camera_model")
		w.menu._save()
		await scene_changed
		w = current_scene
		await settle()
		check(w.pause_panel.visible and w.map_index == 2, "Map and pause restored")
		w._resume()
		await settle()
		var b: bool = variant == 1
		check(w.rig.rc12 != b,"Independent camera restored after reload")
		check(w.rc12_physics == b and w.menu.state.physics_model == variant,"Saved profile")
		check(w.car.spec.anti_roll == (10800 if b else 13000),"Sport calibration")
		check(w.parking.cars.Hatch.body.spec.anti_roll == (5700 if b else 8900),"Hatch calibration")
		for obj in [w.car,w.driver,w.car.wheels[0],w.parking.cars.Offroad.body]:
			check(obj.get_script().resource_path.contains("/rc12/") == b,"Matched "+obj.get_script().resource_path)
		check(w.session.state=="foot" and w.car.road_mask==32,"Owner and wheel layer")
		w.select_map(0)
		await settle()
		w.controls.vehicle_edge = true
		for i in 550:
			await physics_frame
			if w.session.state=="drive": break
		check(w.session.state=="drive","Board Sport")
		await settle()
		var key := InputEventKey.new()
		key.physical_keycode=KEY_W
		key.keycode=KEY_W
		key.pressed=true
		Input.parse_input_event(key)
		for i in 120: await physics_frame
		key.pressed=false
		Input.parse_input_event(key)
		check(w.car.linear_velocity.length()>2.0,"Drive Sport "+str(w.car.linear_velocity.length()))
		# The departure capsule crosses cone_02 on the first straight.
		w.interact()
		for i in 12: await physics_frame
		check(w.session.state=="drive","Blocked departure beside Riverside cone")
		for i in 23: await physics_frame
		w.interact()
		await settle()
		check(w.session.state=="foot" and w.session.car._unattended_coast,"Moving departure with physics "+str(variant))
		w.select_map(2)
		await settle()
	w.vehicle_audio.bind_vehicle(null)
	change_scene_to_file("res://lab/DrivingLab.tscn")
	await scene_changed
	await settle()
	for model in [1,2,0]:
		var lab = current_scene
		lab.menu.open()
		lab.menu._change(model,"vehicle")
		lab.menu._change(0,"camera_model")
		lab.menu._change(1 if model else 0,"physics_model")
		lab.menu._save()
		await scene_changed
		await settle()
		lab = current_scene
		check(lab.vehicle_id == model and lab.rc12_physics == (model != 0),"Lab model "+str(model))
		for mode in 4:
			lab.menu._change(mode,"drive")
			await physics_frame
			check(lab.car.drive_mode == mode,"Drive mode "+str(mode))
		check(lab.car.wheels.all(func(wheel): return wheel.grounded),"Four supported wheels")
		lab.vehicle_audio.bind_vehicle(null)
	unload_current_scene()
	var until := Time.get_ticks_msec() + 400
	while Time.get_ticks_msec() < until:
		OS.delay_msec(8)
		await process_frame
	print("PHYSICS AB failures=",failures)
	quit(int(failures>0))
