extends SceneTree

var failures := 0
var checks := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func run() -> void:
	var lab = preload("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	await process_frame
	var menu = lab.menu
	print("Renderer ", RenderingServer.get_current_rendering_method(), " profile ", menu.profile_path)
	menu._defaults()
	menu.open()
	var initial: Dictionary = menu.state.duplicate()
	var seen := {}
	var city_rt: bool = "presentation" in lab and lab.presentation.supports_city_rt()
	var reachable := 0
	check(menu.pages.size() == 6, "Six top-level tabs")
	check(menu.GROUPS["Графика"].has("Трассировка лучей"), "RT belongs to Graphics")
	for row in menu.pages[1].get_children():
		if row is Label and row.text=="ТРАССИРОВКА ЛУЧЕЙ":
			check(city_rt, "No empty RT header on unsupported devices")
	for i in menu.pages.size():
		menu.tabs.get_child(i).pressed.emit()
		await process_frame
		await process_frame
		check(menu.pages[i].is_visible_in_tree() and not menu.scroll.get_h_scroll_bar().visible, "Page %d" % i)
		for key in menu.CATEGORIES.values()[i]:
			check(menu.ROWS.has(key) and not seen.has(key), "Unique setting " + key)
			seen[key] = true
			var requires_rt: bool = key=="rt_master" or key in menu.RT_PARENT.values() or key in menu.RT_PARENT
			if key == "weather_cycle" and not lab.has_method("_advance_weather_cycle"):
				check(not menu.controls.has(key), "Weather cycle is city-only")
				continue
			if (not menu.forward and key in menu.FORWARD_ONLY) or (not city_rt and requires_rt):
				check(not menu.controls.has(key), "Hidden unsupported setting " + key)
				continue
			reachable += 1
			check(menu.controls.has(key) and menu.controls[key].is_visible_in_tree(), key)
	check(seen.size() == menu.ROWS.size() and reachable == menu.controls.size(), "Every supported setting reachable")
	menu._step_section(1)
	check(menu.section_index == 0, "Wrap to display")
	var path: String = menu.profile_path
	menu.mobile = not menu.mobile
	check(path != menu.profile_path and menu.profile_path != menu.LEGACY_PATH, "Independent profiles")
	menu.mobile = not menu.mobile
	var legacy := ConfigFile.new()
	legacy.set_value("lab","version",1)
	var foreign := 4 if menu.mobile else 2
	legacy.set_value("lab","preset",foreign)
	legacy.set_value("lab","vehicle",2)
	legacy.set_value("lab","engine_volume",4)
	legacy.set_value("lab","aid_speed",1)
	legacy.set_value("lab","weather",3)
	legacy.set_value("lab","adaptive",2)
	legacy.set_value("lab","fps",3)
	legacy.set_value("lab","vsync",int(not menu.mobile))
	menu._restore(legacy, true)
	check(menu.state.preset == menu.default_profile and menu.state.fps == initial.fps, "Local device preset on legacy migration")
	check(menu.state.adaptive == initial.adaptive and menu.state.vsync == initial.vsync, "Local presentation")
	check(menu.state.vehicle == 2 and menu.state.engine_volume == 4 and menu.state.aid_speed == 1 and menu.state.weather == 3, "Preserve gameplay on migration")
	menu._restore(legacy, false)
	check(menu.state.preset == foreign and menu.state.fps == 3, "Separate profile is intentional")
	var local := 2 if menu.mobile else 6
	legacy.set_value("lab","preset",local)
	menu._restore(legacy, true)
	check(menu.state.preset == local and menu.state.fps == 3, "Matching legacy preset")
	menu._defaults()
	legacy.set_value("lab","preset",7)
	legacy.set_value("lab","steer",3)
	legacy.set_value("lab","af",9)
	var old_af: int = menu.state.af
	menu._restore(legacy, true)
	check(menu.state.preset == 7 and menu.state.steer == 3 and menu.state.af == old_af, "Legacy custom and invalid value")
	menu._change(3, "dirt")
	var saved: Dictionary = menu.state.duplicate()
	var config := ConfigFile.new()
	check(config.parse(menu._config().encode_to_text()) == OK, "Serialize")
	menu._defaults()
	menu._restore(config)
	menu._apply()
	check(menu.state == saved, "Custom round trip")
	menu.compare.pressed.emit()
	check(menu.state.dirt == initial.dirt and menu.state.steer == 3 and menu.comparing, "Before preview")
	menu.compare.pressed.emit()
	check(menu.state == saved and not menu.comparing, "Recover changes")
	for i in 7:
		menu._profile(i)
		for key in menu.ADVANCED:
			check(menu.state[key] == 0, "Optional effect " + key)
	if menu.forward:
		menu._profile(6)
		menu._change(2, "adaptive")
		lab.adaptive._change_profile(1, 2.0)
		check(menu.state.preset == 8 and menu.state.af == 4, "Promote past custom")
		for key in menu.ADVANCED:
			check(menu.state[key] == int(key not in ["motion_blur","auto_exposure"]), "Ultra+ " + key)
		check(not lab.camera.attributes, "Preset promotion keeps manual exposure")
		lab.adaptive._change_profile(-1, 18.0)
		check(menu.state.preset == 6 and menu.state.gi == 0, "Demote past custom")
		menu._change(0, "adaptive")
		for aa in [1,3,4]:
			menu._change(aa, "aa")
			menu._change(2, "filter")
			check(menu.controls.aa.disabled and not root.use_taa and root.msaa_3d == 0 and root.screen_space_aa == 0, "FSR 2 owns AA")
			check(root.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2, "Native FSR 2")
			lab.adaptive._apply_scale(85)
			check(root.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2, "Adaptive FSR 2")
			menu._change(3, "sharpness")
			check(root.fsr_sharpness == 0.0, "RCAS")
			menu._change(0, "filter")
			check(not menu.controls.aa.disabled and menu.controls.aa.selected == aa, "Restore AA choice")
			check(root.use_taa == (aa == 4) and root.msaa_3d == (2 if aa == 3 else 0) and root.screen_space_aa == int(aa == 1), "Restore viewport AA")
	else:
		menu._profile(8)
		menu.state.filter = 2
		menu.state.aa = 4
		menu._apply()
		check(menu.preset.is_item_disabled(8) and menu.state.preset != 8 and not root.use_taa, "Mobile fallback")
		for key in menu.FORWARD_ONLY:
			check(not menu.controls.has(key) and menu.state[key] == 0, "Unsupported " + key)
	menu._compare()
	menu._cancel()
	check(menu.state == initial and not paused and not menu.comparing, "Cancel during preview")
	lab.queue_free()
	await process_frame
	print("Settings checks ", checks, ", failures ", failures)
	quit(1 if failures else 0)
