extends SceneTree

## Contract test for the assistant profile lifecycle.
## The full Settings scene needs a driving lab, so this catches regressions
## in the standard/custom/reset plumbing in headless CI without a device.
func _initialize() -> void:
	var source := FileAccess.get_file_as_string("res://lab/Settings.gd")
	var required := [
		"const ASSIST_KEYS",
		"var custom_assists",
		"if index == CUSTOM:",
		"state.preset = CUSTOM",
		"custom_assists[key] = index",
		"preset.set_item_disabled(CUSTOM,false)",
		"custom_\" + key",
	]
	var failures := 0
	for token in required:
		if not source.contains(token):
			push_error("assistant profile contract missing: " + token)
			failures += 1
	print("Settings assist profile failures ", failures)
	quit(int(failures != 0))
