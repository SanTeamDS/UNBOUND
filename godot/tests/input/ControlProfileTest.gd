extends SceneTree
## Headless regression test for arbitrary keyboard and gamepad remapping.
func _init() -> void:
    var profile := preload("res://game/ui/ControlProfile.gd").new()
    profile.reset_defaults(false)
    profile.set_key("accelerate", KEY_F13)
    var key_event := InputEventKey.new()
    key_event.physical_keycode = KEY_F13
    key_event.pressed = true
    assert(profile.event_matches(key_event, "accelerate"), "F13 must map to accelerate")
    profile.set_pad_button("camera", 17)
    var pad_event := InputEventJoypadButton.new()
    pad_event.button_index = 17
    pad_event.pressed = true
    assert(profile.event_matches(pad_event, "camera"), "arbitrary Elite button must map to camera")
    profile.set_pad_axis("steer_right", JOY_AXIS_RIGHT_X, 1)
    assert(int(profile.pad["steer_right"]["axis"]) == JOY_AXIS_RIGHT_X, "right stick axis must be persisted")
    profile.reset_defaults(false)
    profile.free()
    quit()