extends SceneTree

# Use isolated APPDATA. This writes a v1 fixture and exercises the real scene reload.
const WORLD := preload("res://game/World.tscn")
var failed := 0

func _initialize() -> void:
	create_timer(15,true).timeout.connect(func(): quit(1))
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok: failed += 1

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)

func run() -> void:
	var mobile := OS.has_feature("mobile") or RenderingServer.get_current_rendering_method() == "mobile"
	var path := "user://settings_mobile.cfg" if mobile else "user://settings_pc.cfg"
	if FileAccess.file_exists(path):
		push_error("Run ModeMenuTest with a fresh APPDATA")
		quit(1)
		return
	var cfg := ConfigFile.new()
	var fixture := {"version":1,"drive":3,"aid_abs":1,"aid_tcs":3,"aid_shift":2,"manual":1}
	for k in fixture: cfg.set_value("lab",k,fixture[k])
	if cfg.save(path) != OK:
		quit(1)
		return
	var lab := WORLD.instantiate()
	root.add_child(lab)
	current_scene = lab
	for i in 5: await physics_frame
	var menu: Control = lab.menu
	var warning: Label = lab.hud.get_node("ModeMigration")
	check(warning.text.contains("Normal") and warning.text.contains("TCS½") and not warning.text.contains("ABS"), "Migration notice lists effective aids")
	check(lab.drive_mode == 3 and menu.controls.drive.text == "Normal *" and lab.car.manual, "Normal preserves ID and manual gearbox")
	check(not lab.car.abs_enabled and lab.car.get_assist_strength("tcs") == 0.5 and lab.car.shift_enabled, "Legacy overrides preserved")
	menu.open()
	for i in 4: key(KEY_DOWN)
	key(KEY_ENTER)
	key(KEY_UP)
	check(menu.editing == menu.controls.drive and menu.info.text.contains(menu.MODE_HINTS[2]) and lab.drive_mode == 3, "Drift preview without switching")
	key(KEY_ENTER)
	check(lab.drive_mode == 2 and not lab.car.abs_enabled and lab.car.tcs_enabled and not lab.car.stability_enabled, "Switch retains overrides")
	key(KEY_ESCAPE)
	check(menu.confirmation.visible and menu.choices[1].has_focus(), "Save mode selected by default")
	key(KEY_ENTER)
	check(cfg.load(path) == OK and cfg.get_value("lab","version") == 2 and cfg.get_value("lab","aid_tcs") == 3, "Version 2 explicit save")
	for map in [1,2,0]:
		lab.select_map(map)
		for i in 5: await physics_frame
		check(lab.map_index == map and lab.car.manual and not lab.car.abs_enabled and lab.car.get_assist_strength("tcs") == 0.5, "Map %d retains overrides" % map)
	menu.open()
	key(KEY_DOWN)
	key(KEY_ENTER)
	key(KEY_DOWN)
	key(KEY_ENTER)
	key(KEY_ESCAPE)
	check(menu.confirmation.visible and menu.choices[1].has_focus(), "Save vehicle selected by default")
	key(KEY_ENTER)
	await scene_changed
	lab = current_scene
	check(lab.vehicle_id == 1 and lab.drive_mode == 2 and not lab.hud.has_node("ModeMigration"), "Reload selects Hatch and skips old warning")
	check(lab.car.manual and not lab.car.abs_enabled and lab.car.get_assist_strength("tcs") == 0.5 and lab.car.shift_enabled, "New vehicle restores overrides")
	lab.menu.open_assists()
	await process_frame
	await process_frame
	for i in 3: key(KEY_UP)
	key(KEY_ENTER)
	check(not lab.menu.modified() and lab.car.abs_enabled and not lab.car.tcs_enabled and lab.car.manual, "Explicit reset restores only mode aids")
	lab.menu._cancel()
	check(lab.menu.modified() and not lab.car.abs_enabled and lab.car.tcs_enabled, "Cancel rolls back reset")
	lab.vehicle_audio.bind_vehicle(null)
	lab.queue_free()
	await process_frame
	OS.delay_msec(350)
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	quit(failed)
