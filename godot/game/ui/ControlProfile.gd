extends Node
## Persistent, device-agnostic control profile used by desktop, gamepad and touch input.
signal changed

const PATH := "user://controls.cfg"
const ACTIONS := ["accelerate", "brake", "steer_left", "steer_right", "handbrake", "jump", "interact", "camera", "lights", "pause"]
const LABELS := {"accelerate":"Газ / вперёд", "brake":"Тормоз / назад", "steer_left":"Руль влево", "steer_right":"Руль вправо", "handbrake":"Ручник", "jump":"Прыжок", "interact":"Взаимодействие", "camera":"Камера", "lights":"Фары", "pause":"Пауза"}
const DEFAULT_KEYS := {"accelerate":KEY_W, "brake":KEY_S, "steer_left":KEY_A, "steer_right":KEY_D, "handbrake":KEY_SPACE, "jump":KEY_SPACE, "interact":KEY_E, "camera":KEY_V, "lights":KEY_L, "pause":KEY_ESCAPE}
const DEFAULT_PAD := {"accelerate": {"kind":"axis", "axis":JOY_AXIS_TRIGGER_RIGHT, "sign":1}, "brake": {"kind":"axis", "axis":JOY_AXIS_TRIGGER_LEFT, "sign":1}, "steer_left": {"kind":"axis", "axis":JOY_AXIS_LEFT_X, "sign":-1}, "steer_right": {"kind":"axis", "axis":JOY_AXIS_LEFT_X, "sign":1}, "handbrake": {"kind":"button", "button":JOY_BUTTON_A}, "jump": {"kind":"button", "button":JOY_BUTTON_A}, "interact": {"kind":"button", "button":JOY_BUTTON_Y}, "camera": {"kind":"button", "button":JOY_BUTTON_BACK}, "lights": {"kind":"button", "button":JOY_BUTTON_DPAD_UP}, "pause": {"kind":"button", "button":JOY_BUTTON_START}}
const TOUCH_DEFAULTS := {"accelerate": {"position":Vector2(.90,.82),"size":1.0,"alpha":.76}, "brake": {"position":Vector2(.78,.82),"size":1.0,"alpha":.76}, "steer_left": {"position":Vector2(.10,.82),"size":1.0,"alpha":.76}, "steer_right": {"position":Vector2(.20,.82),"size":1.0,"alpha":.76}, "handbrake": {"position":Vector2(.67,.84),"size":1.0,"alpha":.76}, "jump": {"position":Vector2(.90,.62),"size":1.0,"alpha":.76}, "interact": {"position":Vector2(.80,.62),"size":1.0,"alpha":.76}}

var keys: Dictionary = {}
var pad: Dictionary = {}
var touch: Dictionary = {}
var mouse_sensitivity := 1.0
var look_sensitivity := 1.0
var left_stick_sensitivity := 1.0
var right_stick_sensitivity := 1.0
var left_deadzone := 0.14
var right_deadzone := 0.14
var trigger_deadzone := 0.05

func _ready() -> void:
    reset_defaults(false)
    load_profile()

func reset_defaults(emit_signal := true) -> void:
    keys = DEFAULT_KEYS.duplicate()
    pad = {}
    for action in DEFAULT_PAD:
        pad[action] = DEFAULT_PAD[action].duplicate()
    touch = {}
    for action in TOUCH_DEFAULTS:
        touch[action] = TOUCH_DEFAULTS[action].duplicate()
    mouse_sensitivity = 1.0
    look_sensitivity = 1.0
    left_stick_sensitivity = 1.0
    right_stick_sensitivity = 1.0
    left_deadzone = .14
    right_deadzone = .14
    trigger_deadzone = .05
    if emit_signal:
        save_profile()

func load_profile() -> void:
    var cfg := ConfigFile.new()
    if cfg.load(PATH) != OK:
        return
    for action in ACTIONS:
        var key_value = cfg.get_value("keyboard", action, keys[action])
        if key_value is int:
            keys[action] = key_value
        var pad_value = cfg.get_value("gamepad", action, pad[action])
        if pad_value is Dictionary:
            pad[action] = pad_value
        var touch_value = cfg.get_value("touch", action, touch.get(action, {}))
        if touch_value is Dictionary:
            touch[action] = touch_value
    mouse_sensitivity = float(cfg.get_value("mouse", "sensitivity", mouse_sensitivity))
    look_sensitivity = float(cfg.get_value("mouse", "look_sensitivity", look_sensitivity))
    left_stick_sensitivity = float(cfg.get_value("gamepad", "left_stick_sensitivity", left_stick_sensitivity))
    right_stick_sensitivity = float(cfg.get_value("gamepad", "right_stick_sensitivity", right_stick_sensitivity))
    left_deadzone = float(cfg.get_value("gamepad", "left_deadzone", left_deadzone))
    right_deadzone = float(cfg.get_value("gamepad", "right_deadzone", right_deadzone))
    trigger_deadzone = float(cfg.get_value("gamepad", "trigger_deadzone", trigger_deadzone))

func save_profile() -> void:
    var cfg := ConfigFile.new()
    for action in ACTIONS:
        cfg.set_value("keyboard", action, keys.get(action, -1))
        cfg.set_value("gamepad", action, pad.get(action, {}))
        cfg.set_value("touch", action, touch.get(action, {}))
    cfg.set_value("mouse", "sensitivity", mouse_sensitivity)
    cfg.set_value("mouse", "look_sensitivity", look_sensitivity)
    cfg.set_value("gamepad", "left_stick_sensitivity", left_stick_sensitivity)
    cfg.set_value("gamepad", "right_stick_sensitivity", right_stick_sensitivity)
    cfg.set_value("gamepad", "left_deadzone", left_deadzone)
    cfg.set_value("gamepad", "right_deadzone", right_deadzone)
    cfg.set_value("gamepad", "trigger_deadzone", trigger_deadzone)
    cfg.save(PATH)
    changed.emit()

func set_key(action:String, keycode:int) -> void:
    if action not in ACTIONS: return
    keys[action] = keycode
    save_profile()

func clear_key(action:String) -> void:
    set_key(action, -1)

func set_pad_button(action:String, button:int) -> void:
    if action not in ACTIONS: return
    pad[action] = {"kind":"button", "button":button}
    save_profile()

func set_pad_axis(action:String, axis:int, sign:int) -> void:
    if action not in ACTIONS: return
    pad[action] = {"kind":"axis", "axis":axis, "sign":sign}
    save_profile()

func set_touch(action:String, position:Vector2, size:float, alpha:float) -> void:
    if action not in ACTIONS: return
    touch[action] = {"position":position, "size":clampf(size,.5,2.0), "alpha":clampf(alpha,.1,1.0)}
    save_profile()

func key_name(action:String) -> String:
    var value := int(keys.get(action, -1))
    return "Не назначено" if value < 0 else OS.get_keycode_string(value)

func pad_name(action:String) -> String:
    var binding:Dictionary = pad.get(action, {})
    if binding.get("kind", "") == "button": return "Кнопка %s" % str(binding.get("button", -1))
    if binding.get("kind", "") == "axis": return "Ось %s %s" % [str(binding.get("axis", -1)), "+" if int(binding.get("sign",1)) > 0 else "-"]
    return "Не назначено"

func is_key_pressed(action:String) -> bool:
    var key := int(keys.get(action, -1))
    return key >= 0 and Input.is_physical_key_pressed(key)

func axis_value(value:float, deadzone:float, sensitivity:float) -> float:
    var magnitude := absf(value)
    if magnitude <= deadzone: return 0.0
    var normalized := (magnitude - deadzone) / maxf(.001, 1.0 - deadzone)
    return signf(value) * pow(normalized, 1.0 / maxf(.1, sensitivity))