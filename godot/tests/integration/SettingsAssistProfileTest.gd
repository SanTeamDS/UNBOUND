extends SceneTree
## Exercise the same profile transitions as the menu without writing user settings.
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var lab = preload("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	await process_frame
	var menu = lab.menu
	menu._defaults()
	var standard: int = menu.state.preset
	menu._change(3, "aid_tcs")
	check(menu.state.preset == menu.CUSTOM, "Changing an assist selects the custom profile")
	check(not menu.preset.is_item_disabled(menu.CUSTOM), "Custom profile is selectable")
	menu._profile(standard)
	check(menu.state.aid_tcs == menu.DEFAULTS.aid_tcs, "Standard profile restores defaults")
	var saved: ConfigFile = menu._config()
	menu._defaults()
	menu._restore(saved)
	menu._profile(menu.CUSTOM)
	check(menu.state.aid_tcs == 3, "Custom assists survive a save and reload of a standard profile")
	menu._defaults()
	check(menu.state.aid_tcs == menu.DEFAULTS.aid_tcs, "Reset clears the active override")
	print("Settings assist profile failures ", failures)
	lab.vehicle_audio.bind_vehicle(null)
	lab.queue_free()
	await process_frame
	quit(int(failures != 0))
