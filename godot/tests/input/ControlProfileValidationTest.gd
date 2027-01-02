extends SceneTree

var failures := 0

func _initialize() -> void:
    run.call_deferred()

func check(condition: bool, label: String) -> void:
    if not condition:
        push_error(label)
        failures += 1

func run() -> void:
    var profile = preload("res://game/ui/ControlProfile.gd").new()
    profile.storage_path = "user://qa-input-validation.cfg"
    root.add_child(profile)
    profile.reset_defaults(false)
    profile.pad.map = profile.DEFAULT_PAD.reset.duplicate()
    profile.pad.reset = {}
    profile.sanitize_profile()
    check(profile.pad.map.button == JOY_BUTTON_B, "Intentional B map binding survives")
    profile.pad.reset = profile.DEFAULT_PAD.reset.duplicate()
    profile.pad.horn = profile.DEFAULT_PAD.map.duplicate()
    profile.sanitize_profile()
    check(profile.pad.map.is_empty() and profile.pad.horn.button == JOY_BUTTON_DPAD_DOWN, "Map repair respects custom D-pad")
    profile.reset_defaults(false)
    profile.set_touch("accelerate", Vector2(4.0, -2.0), 9.0, -3.0)
    var touch: Dictionary = profile.touch["accelerate"]
    check(touch.position == Vector2(1.0, 0.0), "touch position clamps")
    check(is_equal_approx(float(touch.size), 2.0), "touch size clamps")
    check(is_equal_approx(float(touch.alpha), 0.1), "touch alpha clamps")

    profile.mouse_sensitivity = INF
    profile.look_sensitivity = NAN
    profile.left_stick_sensitivity = 99.0
    profile.right_stick_sensitivity = -5.0
    profile.left_deadzone = NAN
    profile.right_deadzone = 2.0
    profile.trigger_deadzone = -1.0
    profile.keys["accelerate"] = INF
    profile.pad["accelerate"] = {"kind":"axis", "axis":INF, "sign":NAN}
    profile.touch["brake"] = {"position":Vector2(INF, NAN), "size":NAN, "alpha":INF}
    profile.sanitize_profile()
    check(is_equal_approx(profile.mouse_sensitivity, 1.0), "non-finite mouse sensitivity rejected")
    check(is_equal_approx(profile.look_sensitivity, 1.0), "non-finite look sensitivity rejected")
    check(is_equal_approx(profile.left_stick_sensitivity, 4.0), "stick sensitivity upper clamp")
    check(is_equal_approx(profile.right_stick_sensitivity, 0.1), "stick sensitivity lower clamp")
    check(is_equal_approx(profile.left_deadzone, 0.14), "deadzone non-finite fallback")
    check(is_equal_approx(profile.right_deadzone, 0.95), "deadzone upper clamp")
    check(is_equal_approx(profile.trigger_deadzone, 0.0), "deadzone lower clamp")
    check(int(profile.keys["accelerate"]) == -1, "invalid key rejected")
    check(int(profile.pad["accelerate"].axis) == int(profile.DEFAULT_PAD["accelerate"].axis), "invalid axis fallback")
    check(profile.touch["brake"].position == profile.TOUCH_DEFAULTS["brake"].position, "non-finite position fallback")

    var saved := profile.save_profile()
    check(saved, "profile save succeeds")
    profile.load_profile()
    check(profile.keys.accelerate == KEY_W and profile.touch.accelerate == profile.TOUCH_DEFAULTS.accelerate,"Restore corrupted accelerator")
    check(profile.left_stick_sensitivity == 1 and profile.right_stick_sensitivity == 1,"Restore fixture sensitivity")
    profile.clear_key("accelerate")
    profile.load_profile()
    check(profile.keys.accelerate == -1,"Preserve intentionally cleared accelerator")
    profile.queue_free()
    await process_frame
    print("ControlProfile validation failures ", failures)
    quit(int(failures != 0))
