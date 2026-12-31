extends SceneTree

const Settings := preload("res://lab/Settings.gd")

func _initialize() -> void:
    var cfg := ConfigFile.new()
    # Preset 2 is a legacy desktop profile and exercises migration_keys().
    cfg.set_value("lab", "preset", 2)
    var keys: Array = Settings.migration_keys(cfg, false)
    var ok := keys.has("vehicle") and keys.has("engine_volume") and keys.has("touch")
    print("Settings migration checks ", 1 if ok else 0, ", failures ", 0 if ok else 1)
    quit(0 if ok else 1)
