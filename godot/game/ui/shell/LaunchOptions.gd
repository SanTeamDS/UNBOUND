extends RefCounted
## Only edit independent fields. Leave renderer presets, migration and vehicle data to Settings.
const Settings := preload("res://shared/SettingsCatalog.gd")
const KEYS := ["sens", "engine_volume", "road_volume", "effects_volume"]
var path := Settings.profile_for(OS.has_feature("mobile") or RenderingServer.get_current_rendering_method() == "mobile")
var values := {}
var saved := {}
var _config := ConfigFile.new()

func read_profile() -> bool:
	_config = ConfigFile.new()
	var source := path
	if not FileAccess.file_exists(path) and FileAccess.file_exists(Settings.LEGACY_PATH):
		source = Settings.LEGACY_PATH
	if FileAccess.file_exists(source):
		if _config.load(source) != OK or _config.get_value("lab", "version", 0) not in [1, Settings.VERSION]:
			return false
		if source == Settings.LEGACY_PATH:
			var keep := Settings.migration_keys(_config, path == Settings.profile_for(true))
			if not keep.is_empty():
				for key in _config.get_section_keys("lab"):
					if key != "version" and key not in keep:
						_config.erase_section_key("lab", key)
	else:
		_config.set_value("lab", "version", Settings.VERSION)
	for key in KEYS:
		var value = _config.get_value("lab", key, Settings.DEFAULTS[key])
		values[key] = value if value is int and value >= 0 and value < Settings.ROWS[key][1].size() else Settings.DEFAULTS[key]
	saved = values.duplicate()
	return true

func advance(key: String, step: int) -> void:
	values[key] = wrapi(values[key] + step, 0, Settings.ROWS[key][1].size())

func caption(key: String) -> String:
	var row: Array = Settings.ROWS[key]
	return "%s   %s%s" % [row[0], row[1][values[key]], "×" if key == "sens" else "%"]

func save() -> bool:
	if values == saved:
		return true
	for key in KEYS:
		_config.set_value("lab", key, values[key])
	if _config.save(path) != OK:
		return false
	saved = values.duplicate()
	return true
