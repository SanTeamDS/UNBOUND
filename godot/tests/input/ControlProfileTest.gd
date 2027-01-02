extends SceneTree
## Headless regression test for arbitrary keyboard and gamepad remapping.
func _init() -> void:
    var profile := preload("res://game/ui/ControlProfile.gd").new()
    profile.storage_path = "user://qa-control-profile.cfg"
    profile.reset_defaults(false)
    var legacy := ConfigFile.new()
    legacy.set_value("lab","bumpers",1)
    legacy.set_value("lab","deadzone",3)
    legacy.set_value("lab","trigger_zone",4)
    profile.import_legacy_pad(legacy)
    assert(profile.legacy_pad_pending and profile.bumper_pedals)
    assert(is_equal_approx(profile.left_deadzone,.2) and is_equal_approx(profile.trigger_deadzone,.15))
    assert(profile.pad_name("accelerate") == "RT")
    assert(profile.pad_name("brake") == "LT")
    assert(profile.pad_name("steer_left") == "Левый стик ←")
    assert(profile.pad_name("steer_right") == "Левый стик →")
    assert(profile.pad_name("jump") == "A")
    assert(profile.pad_name("lights") == "Крестовина ↑")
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
    assert(profile.pad_name("steer_right") == "Правый стик →")
    assert(int(profile.pad["steer_right"]["axis"]) == JOY_AXIS_RIGHT_X, "right stick axis must be persisted")
    profile.reset_defaults(false)
    profile.load_profile()
    legacy.set_value("lab","bumpers",0)
    profile.import_legacy_pad(legacy)
    assert(not profile.legacy_pad_pending and profile.bumper_pedals)
    assert(is_equal_approx(profile.right_deadzone,.2))
    profile.free()
    quit()
