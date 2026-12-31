extends SceneTree

## Static contract test for the touch profile integration.
## It runs without a device and catches regressions where the HUD stops
## consuming per-button position/size/alpha or right-stick sensitivity.
func _initialize() -> void:
	var source := FileAccess.get_file_as_string("res://game/ui/mobile_controls.gd")
	var required := [
		"TOUCH_ACTIONS",
		"touch_alphas",
		"_touch_position",
		"_scale_rect",
		"right_stick_sensitivity",
		"control_profile.touch",
	]
	var failures := 0
	for token in required:
		if not source.contains(token):
			push_error("mobile controls profile contract missing: " + token)
			failures += 1
	print("Mobile controls profile failures ", failures)
	quit(int(failures != 0))
