extends SceneTree

func _initialize() -> void:
	create_timer(8, true).timeout.connect(func(): quit(1))
	run.call_deferred()

func run() -> void:
	var lab = preload("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	await process_frame
	var car = lab.car
	var menu = lab.menu
	var old = menu.state.duplicate()
	lab.open_radial()
	lab.radial.choose(0)
	lab.radial.choose(4)
	await process_frame
	await process_frame
	await process_frame
	# The whole section can fit without scrolling on a tall viewport.
	assert(menu.scroll.get_global_rect().encloses(menu.controls.aid_abs.get_global_rect()))
	assert(paused and menu.visible and menu.controls.aid_abs.has_focus())
	var fields := ["abs_enabled","tcs_enabled","stability_enabled","counter_enabled","speed_enabled","drift_enabled","parking_enabled","shift_enabled","start_enabled","split_enabled"]
	var keys := ["aid_abs","aid_tcs","aid_esc","aid_counter","aid_speed","aid_drift","aid_parking","aid_shift","aid_start","aid_split"]
	menu._change(1, "ackermann")
	assert(car.ackermann == 0.25 and old.preset == menu.state.preset)
	menu._all_assists(1)
	for i in keys.size():
		menu._change(2, keys[i])
		for mode in 4:
			lab.cycle_mode()
			for j in fields.size():
				assert(car.get(fields[j]) == (i == j), keys[i] + " " + fields[j])
		menu._change(1, keys[i])
	menu._all_assists(2)
	for key in fields: assert(car.get(key))
	menu._change(3, "drive")
	car._steer(0.016, 18, 5, 0, 0.3)
	assert(car.correction > 0)
	menu._change(1, "aid_counter")
	assert(car.correction == 0 and car.stability_enabled)
	menu._change(2, "aid_counter")
	car._steer(0.5, 18, 5, 0, 0.3)
	var full_counter: float = car.counter_applied
	menu._change(3, "aid_counter")
	car._steer(0.5, 18, 5, 0, 0.3)
	assert(full_counter > 0 and is_equal_approx(car.counter_applied, full_counter * 0.5))
	menu._change(1, "aid_counter")
	car.steer = 0.5
	car._steer(0.016, 14, 0, 0, 0)
	var full_limit: float = car.steering_limit
	menu._change(3, "aid_speed")
	car._steer(0.016, 14, 0, 0, 0)
	var soft_limit: float = car.steering_limit
	menu._change(1, "aid_speed")
	car._steer(0.016, 14, 0, 0, 0)
	assert(full_limit < soft_limit and soft_limit < car.steering_limit)
	menu._change(2, "aid_speed")
	car.steer = 0.0
	var cfg := ConfigFile.new()
	cfg.set_value("lab", "version", 1)
	for key in keys: cfg.set_value("lab", key, menu.state[key])
	menu._all_assists(0)
	assert(car.stability_enabled and car.tcs_enabled and car.abs_enabled, "Normal defaults")
	assert(not menu.modified() and not lab.hud.mode_button.text.contains("*"))
	for mode in 4:
		menu._change(mode,"drive")
		var defaults: Dictionary = car.assist_defaults(mode)
		for i in keys.size():
			var enabled: bool = defaults[keys[i].trim_prefix("aid_")]
			assert(car.get(fields[i]) == enabled)
			assert(menu.controls[keys[i]].get_item_text(0).ends_with(menu.OFF_ON[int(enabled)]))
			assert((car.get_assist_strength(keys[i].trim_prefix("aid_")) > 0) == enabled)
	menu._restore(cfg)
	menu._apply()
	assert(car.stability_enabled and not car.counter_enabled)
	menu._change(2, "vehicle")
	menu._change(3, "passengers")
	menu._change(8, "cargo")
	assert(menu._value("cargo") == 300 and menu.state.passengers == 3)
	menu._change(0, "vehicle")
	assert(menu._value("cargo") == 60 and menu.state.passengers == 1)
	assert(menu.controls.cargo.is_item_disabled(3))
	menu._cancel()
	assert(not paused and menu.state == old and car.ackermann == old.ackermann * 0.25)
	lab.queue_free()
	await process_frame
	print("Assist overrides PASS")
	quit()
