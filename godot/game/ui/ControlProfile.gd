extends Node
## Persistent, device-agnostic control profile used by desktop, gamepad and touch input.
signal changed
signal save_failed(error: int)
signal profile_sanitized

const SENSITIVITY_MIN := 0.1
const SENSITIVITY_MAX := 4.0
const DEADZONE_MIN := 0.0
const DEADZONE_MAX := 0.95
const PAD_BUTTON_MAX := 255
const PAD_AXIS_MAX := 31

const PATH := "user://controls.cfg"
const ACTIONS := ["accelerate", "brake", "steer_left", "steer_right", "handbrake", "jump", "interact", "camera", "lights", "pause", "map", "radial", "reset", "view"]
const LABELS := {"accelerate":"Газ / вперёд", "brake":"Тормоз / назад", "steer_left":"Руль влево", "steer_right":"Руль вправо", "handbrake":"Ручник", "jump":"Прыжок", "interact":"Взаимодействие", "camera":"Камера", "lights":"Фары", "pause":"Пауза", "map":"Карта", "radial":"Круговое меню", "reset":"Вернуть автомобиль", "view":"Сменить вид"}
const DEFAULT_KEYS := {"accelerate":KEY_W, "brake":KEY_S, "steer_left":KEY_A, "steer_right":KEY_D, "handbrake":KEY_SPACE, "jump":KEY_SPACE, "interact":KEY_E, "camera":KEY_V, "lights":KEY_L, "pause":KEY_ESCAPE, "map":KEY_T, "radial":KEY_TAB, "reset":KEY_BACKSPACE, "view":KEY_V}
const DEFAULT_PAD := {"accelerate": {"kind":"axis", "axis":JOY_AXIS_TRIGGER_RIGHT, "sign":1}, "brake": {"kind":"axis", "axis":JOY_AXIS_TRIGGER_LEFT, "sign":1}, "steer_left": {"kind":"axis", "axis":JOY_AXIS_LEFT_X, "sign":-1}, "steer_right": {"kind":"axis", "axis":JOY_AXIS_LEFT_X, "sign":1}, "handbrake": {"kind":"button", "button":JOY_BUTTON_A}, "jump": {"kind":"button", "button":JOY_BUTTON_A}, "interact": {"kind":"button", "button":JOY_BUTTON_Y}, "camera": {"kind":"button", "button":JOY_BUTTON_BACK}, "lights": {"kind":"button", "button":JOY_BUTTON_DPAD_UP}, "pause": {"kind":"button", "button":JOY_BUTTON_START}, "map": {"kind":"button", "button":JOY_BUTTON_DPAD_DOWN}, "radial": {"kind":"button", "button":JOY_BUTTON_BACK}, "reset": {"kind":"button", "button":JOY_BUTTON_LEFT_STICK}, "view": {"kind":"button", "button":JOY_BUTTON_RIGHT_STICK}}
const TOUCH_DEFAULTS := {"accelerate": {"position":Vector2(.90,.82),"size":1.0,"alpha":.76}, "brake": {"position":Vector2(.78,.82),"size":1.0,"alpha":.76}, "steer_left": {"position":Vector2(.10,.82),"size":1.0,"alpha":.76}, "steer_right": {"position":Vector2(.20,.82),"size":1.0,"alpha":.76}, "handbrake": {"position":Vector2(.67,.84),"size":1.0,"alpha":.76}, "jump": {"position":Vector2(.90,.62),"size":1.0,"alpha":.76}, "interact": {"position":Vector2(.80,.62),"size":1.0,"alpha":.76}}

var keys: Dictionary = {}
var pad: Dictionary = {}
var touch: Dictionary = {}
var mouse_sensitivity := 1.0
var look_sensitivity := 1.0
var left_stick_sensitivity := 1.0
var right_stick_sensitivity := 1.0
var legacy_pad_pending := false
var has_saved_zones := false
var has_saved_bumpers := false
var bumper_pedals := false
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
    bumper_pedals = false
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
        if action in TOUCH_DEFAULTS and touch_value is Dictionary:
            touch[action] = touch_value
    mouse_sensitivity = float(cfg.get_value("mouse", "sensitivity", mouse_sensitivity))
    look_sensitivity = float(cfg.get_value("mouse", "look_sensitivity", look_sensitivity))
    left_stick_sensitivity = float(cfg.get_value("gamepad", "left_stick_sensitivity", left_stick_sensitivity))
    right_stick_sensitivity = float(cfg.get_value("gamepad", "right_stick_sensitivity", right_stick_sensitivity))
    has_saved_bumpers = cfg.has_section_key("gamepad","bumper_pedals")
    bumper_pedals = cfg.get_value("gamepad","bumper_pedals",false) == true
    has_saved_zones = cfg.has_section_key("gamepad","left_deadzone")
    left_deadzone = float(cfg.get_value("gamepad", "left_deadzone", left_deadzone))
    right_deadzone = float(cfg.get_value("gamepad", "right_deadzone", right_deadzone))
    trigger_deadzone = float(cfg.get_value("gamepad", "trigger_deadzone", trigger_deadzone))
    sanitize_profile()

func import_legacy_pad(cfg:ConfigFile) -> void:
    if not has_saved_bumpers and cfg.has_section_key("lab","bumpers"):
        legacy_pad_pending = true
        bumper_pedals = cfg.get_value("lab","bumpers",0) == 1
    if not has_saved_zones and (cfg.has_section_key("lab","deadzone") or cfg.has_section_key("lab","trigger_zone")):
        legacy_pad_pending = true
        var sticks := [0.05,0.1,0.14,0.2,0.3]
        var triggers := [0.0,0.03,0.05,0.1,0.15]
        left_deadzone = sticks[_finite_int(cfg.get_value("lab","deadzone",2),2,0,4)]
        right_deadzone = left_deadzone
        trigger_deadzone = triggers[_finite_int(cfg.get_value("lab","trigger_zone",2),2,0,4)]

func _finite_clamp(value: Variant, fallback: float, minimum: float, maximum: float) -> float:
    if not (value is int or value is float):
        return fallback
    var number := float(value)
    if not is_finite(number):
        return fallback
    return clampf(number, minimum, maximum)

func _finite_int(value: Variant, fallback: int, minimum: int, maximum: int) -> int:
    if not (value is int or value is float):
        return fallback
    var number := float(value)
    if not is_finite(number):
        return fallback
    return clampi(int(number), minimum, maximum)

func _sanitize_touch(action: String, value: Variant) -> Dictionary:
    var result: Dictionary = TOUCH_DEFAULTS.get(action, {}).duplicate()
    if not value is Dictionary:
        return result
    var position: Variant = value.get("position", result.get("position", Vector2(.5, .5)))
    if position is Vector2 and is_finite(position.x) and is_finite(position.y):
        result["position"] = Vector2(clampf(position.x, 0.0, 1.0), clampf(position.y, 0.0, 1.0))
    result["size"] = _finite_clamp(value.get("size", result.get("size", 1.0)), float(result.get("size", 1.0)), .5, 2.0)
    result["alpha"] = _finite_clamp(value.get("alpha", result.get("alpha", .76)), float(result.get("alpha", .76)), .1, 1.0)
    return result

func _sanitize_pad(action: String, value: Variant) -> Dictionary:
    var fallback: Dictionary = DEFAULT_PAD.get(action, {}).duplicate()
    if not value is Dictionary:
        return fallback
    if value.is_empty(): return {}
    var kind := str(value.get("kind", fallback.get("kind", "")))
    if kind == "button":
        return {"kind":"button", "button":_finite_int(value.get("button", fallback.get("button", 0)), int(fallback.get("button", 0)), 0, PAD_BUTTON_MAX)}
    if kind == "axis":
        var sign := -1 if _finite_int(value.get("sign", fallback.get("sign", 1)), 1, -1, 1) < 0 else 1
        return {"kind":"axis", "axis":_finite_int(value.get("axis", fallback.get("axis", 0)), int(fallback.get("axis", 0)), 0, PAD_AXIS_MAX), "sign":sign}
    # Empty binding is a valid explicit unassigned value.
    return {}

func sanitize_profile() -> void:
    for action in ACTIONS:
        keys[action] = _finite_int(keys.get(action, -1), -1, -1, KEY_CODE_MASK)
        pad[action] = _sanitize_pad(action, pad.get(action, {}))
        if TOUCH_DEFAULTS.has(action):
            touch[action] = _sanitize_touch(action, touch.get(action, {}))
    mouse_sensitivity = _finite_clamp(mouse_sensitivity, 1.0, SENSITIVITY_MIN, SENSITIVITY_MAX)
    look_sensitivity = _finite_clamp(look_sensitivity, 1.0, SENSITIVITY_MIN, SENSITIVITY_MAX)
    left_stick_sensitivity = _finite_clamp(left_stick_sensitivity, 1.0, SENSITIVITY_MIN, SENSITIVITY_MAX)
    right_stick_sensitivity = _finite_clamp(right_stick_sensitivity, 1.0, SENSITIVITY_MIN, SENSITIVITY_MAX)
    left_deadzone = _finite_clamp(left_deadzone, .14, DEADZONE_MIN, DEADZONE_MAX)
    right_deadzone = _finite_clamp(right_deadzone, .14, DEADZONE_MIN, DEADZONE_MAX)
    trigger_deadzone = _finite_clamp(trigger_deadzone, .05, DEADZONE_MIN, DEADZONE_MAX)
    profile_sanitized.emit()

func save_profile() -> bool:
    sanitize_profile()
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
    cfg.set_value("gamepad", "bumper_pedals", bumper_pedals)
    var error := cfg.save(PATH)
    if error != OK:
        save_failed.emit(error)
        return false
    legacy_pad_pending = false
    has_saved_bumpers = true
    has_saved_zones = true
    changed.emit()
    return true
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
    touch[action] = _sanitize_touch(action, {"position":position, "size":size, "alpha":alpha})
    save_profile()

func key_name(action:String) -> String:
    var value := int(keys.get(action, -1))
    return "Не назначено" if value < 0 else OS.get_keycode_string(value)

const PAD_BUTTON_NAMES := {
    JOY_BUTTON_A:"A", JOY_BUTTON_B:"B", JOY_BUTTON_X:"X", JOY_BUTTON_Y:"Y",
    JOY_BUTTON_BACK:"Back / View", JOY_BUTTON_GUIDE:"Guide", JOY_BUTTON_START:"Start / Menu",
    JOY_BUTTON_LEFT_STICK:"LS · нажатие", JOY_BUTTON_RIGHT_STICK:"RS · нажатие",
    JOY_BUTTON_LEFT_SHOULDER:"LB", JOY_BUTTON_RIGHT_SHOULDER:"RB",
    JOY_BUTTON_DPAD_UP:"Крестовина ↑", JOY_BUTTON_DPAD_DOWN:"Крестовина ↓",
    JOY_BUTTON_DPAD_LEFT:"Крестовина ←", JOY_BUTTON_DPAD_RIGHT:"Крестовина →",
    JOY_BUTTON_MISC1:"Share", JOY_BUTTON_TOUCHPAD:"Сенсорная панель",
    JOY_BUTTON_PADDLE1:"Лепесток 1", JOY_BUTTON_PADDLE2:"Лепесток 2",
    JOY_BUTTON_PADDLE3:"Лепесток 3", JOY_BUTTON_PADDLE4:"Лепесток 4",
}

func pad_name(action:String) -> String:
    var binding:Dictionary = pad.get(action, {})
    if binding.get("kind") == "button":
        var button := int(binding.button)
        return PAD_BUTTON_NAMES.get(button, "Доп. кнопка %d" % button)
    if binding.get("kind") == "axis":
        var negative:bool = binding.sign < 0
        match int(binding.axis):
            JOY_AXIS_TRIGGER_LEFT: return "LT"
            JOY_AXIS_TRIGGER_RIGHT: return "RT"
            JOY_AXIS_LEFT_X: return "Левый стик ←" if negative else "Левый стик →"
            JOY_AXIS_LEFT_Y: return "Левый стик ↑" if negative else "Левый стик ↓"
            JOY_AXIS_RIGHT_X: return "Правый стик ←" if negative else "Правый стик →"
            JOY_AXIS_RIGHT_Y: return "Правый стик ↑" if negative else "Правый стик ↓"
            _: return "Доп. регулятор %d %s" % [binding.axis,"−" if negative else "+"]
    return "Не назначено"

func event_matches(event:InputEvent, action:String) -> bool:
    if event is InputEventKey and event.pressed and not event.echo:
        var code: int = event.physical_keycode if event.physical_keycode else event.keycode
        return int(keys.get(action, -1)) >= 0 and code == int(keys.get(action, -1))
    if event is InputEventJoypadButton and event.pressed:
        var binding:Dictionary = pad.get(action, {})
        return binding.get("kind", "") == "button" and int(binding.get("button", -1)) == event.button_index
    return false

func pad_button_pressed(device:int, action:String) -> bool:
    var binding:Dictionary = pad.get(action, {})
    return binding.get("kind", "") == "button" and int(binding.get("button", -1)) >= 0 and Input.is_joy_button_pressed(device, int(binding.get("button", -1)))

func is_key_pressed(action:String) -> bool:
    var key := int(keys.get(action, -1))
    return key >= 0 and Input.is_physical_key_pressed(key)

func axis_value(value:float, deadzone:float, sensitivity:float) -> float:
    var magnitude := absf(value)
    if magnitude <= deadzone: return 0.0
    var normalized := (magnitude - deadzone) / maxf(.001, 1.0 - deadzone)
    return signf(value) * pow(normalized, 1.0 / maxf(.1, sensitivity))