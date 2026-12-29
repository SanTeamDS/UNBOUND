extends SceneTree

const Options := preload("res://game/ui/shell/LaunchOptions.gd")

func _initialize() -> void:
	var model := Options.new()
	model.path = "user://ui-test-%s.cfg" % Time.get_ticks_usec()
	var original := ConfigFile.new()
	original.set_value("lab", "version", 2)
	original.set_value("lab", "sens", 2)
	original.set_value("lab", "weather", 3)
	original.set_value("lab", "preset", 5)
	original.set_value("other", "retain", true)
	if original.save(model.path) != OK or not model.read_profile():
		quit(1)
		return
	model.advance("sens", 1)
	model.advance("engine_volume", -1)
	var result := ConfigFile.new()
	var ok := model.save() and result.load(model.path) == OK
	ok = ok and result.get_value("lab", "sens") == 3 and result.get_value("lab", "engine_volume") == 7
	ok = ok and result.get_value("lab", "weather") == 3 and result.get_value("lab", "preset") == 5
	ok = ok and result.get_value("other", "retain") == true
	var fields := Options.Settings.migration_keys(result, true)
	ok = ok and "sens" in fields and "preset" not in fields and Options.Settings.migration_keys(result, false).is_empty()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(model.path))
	print("PASS LaunchOptionsTest" if ok else "FAIL LaunchOptionsTest")
	quit(0 if ok else 1)
