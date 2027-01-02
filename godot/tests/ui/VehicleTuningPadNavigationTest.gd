extends SceneTree
## UI contract test for gamepad navigation and the assignments entry point.
func _init() -> void:
    var profile := preload("res://game/ui/ControlProfile.gd").new()
    profile.storage_path = "user://qa-tuning-pad.cfg"
    profile.reset_defaults(false)
    var start := InputEventJoypadButton.new()
    start.button_index = JOY_BUTTON_START
    start.pressed = true
    assert(profile.event_matches(start, "pause"), "Start must remain the profile pause action")
    profile.set_pad_button("camera", 17)
    var elite := InputEventJoypadButton.new()
    elite.button_index = 17
    elite.pressed = true
    assert(profile.event_matches(elite, "camera"), "extra gamepad buttons must be accepted")
    var panel := preload("res://game/ui/ControlSettingsPanel.gd").new()
    assert(panel.has_method("_capture_gamepad"), "assignments entry must expose gamepad remapping")
    assert(panel.has_method("_edit_touch"), "assignments entry must expose touch layout editing")
    var tuning_script := preload("res://lab/VehicleTuning.gd")
    assert(tuning_script != null, "VehicleTuning must remain loadable")
    panel.free()
    profile.free()
    quit()
