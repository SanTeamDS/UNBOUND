extends SceneTree

const MenuInput := preload("res://game/ui/shell/MenuInput.gd")

var failures := 0
var presses := 0
var cancellations := 0
var devices: Array[StringName] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var first := Button.new()
	first.position = Vector2(10, 10)
	first.size = Vector2(120, 55)
	var second := Button.new()
	second.position = Vector2(10, 85)
	second.size = first.size
	root.add_child(first)
	root.add_child(second)
	first.focus_neighbor_bottom = first.get_path_to(second)
	first.pressed.connect(func() -> void: presses += 1)

	var handler := MenuInput.new()
	root.add_child(handler)
	handler.register_touch_button(first)
	handler.register_touch_button(second)
	handler.cancel_requested.connect(func() -> void: cancellations += 1)
	handler.device_changed.connect(func(device: StringName) -> void: devices.append(device))

	var start := Vector2(35, 30)
	var drift := InputEventJoypadMotion.new()
	drift.axis = JOY_AXIS_LEFT_X
	drift.axis_value = 0.21
	root.push_input(drift, true)
	_check(devices.is_empty(), "Stick drift does not change the active device")
	drift.axis_value = 0.8
	root.push_input(drift, true)
	_check(devices == [&"gamepad"], "A deliberate stick movement selects gamepad")
	_touch(start, true)
	_check(presses == 0 and handler.last_device == &"touch", "Touch down records the device without pressing")
	_touch(start, false)
	_check(presses == 1 and first.has_focus(), "Touch up activates the button once and transfers focus")
	root.push_input(drift, true)
	_check(handler.last_device == &"touch", "A held stick cannot take over from touch")
	drift.axis_value = 0.0
	root.push_input(drift, true)
	drift.axis_value = -0.8
	root.push_input(drift, true)
	_check(handler.last_device == &"gamepad", "A new stick movement can take over")

	_touch(start, true)
	var drag := InputEventScreenDrag.new()
	drag.index = 3
	drag.position = start + Vector2(40, 0)
	root.push_input(drag, true)
	_touch(start, false)
	_touch(start, true)
	_touch(start, false, true)
	_touch(start, true)
	_touch(Vector2(15, 100), false)
	_check(presses == 1, "Drag, cancel and release on a different button do not activate")

	first.disabled = true
	_touch(start, true)
	_touch(start, false)
	_check(presses == 1, "A disabled button does not activate")
	first.disabled = false

	first.grab_focus()
	_key(KEY_DOWN, true)
	_key(KEY_DOWN, false)
	_check(second.has_focus(), "The built-in keyboard focus navigation works")
	first.grab_focus()
	_pad(JOY_BUTTON_DPAD_DOWN, true)
	_pad(JOY_BUTTON_DPAD_DOWN, false)
	_check(second.has_focus(), "The built-in pad focus navigation works")
	first.grab_focus()
	_key(KEY_ENTER, true)
	_key(KEY_ENTER, true, true)
	_key(KEY_ENTER, false)
	_check(presses == 2, "Keyboard accept activates the focused button once")
	_pad(JOY_BUTTON_A, true)
	_pad(JOY_BUTTON_A, true)
	_pad(JOY_BUTTON_A, false)
	_check(presses == 3, "Pad accept activates the focused button once")

	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, true, true)
	_key(KEY_ESCAPE, false)
	_pad(JOY_BUTTON_B, true)
	_pad(JOY_BUTTON_B, true)
	_pad(JOY_BUTTON_B, false)
	_pad(JOY_BUTTON_B, true)
	_pad(JOY_BUTTON_B, false)
	handler.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	_check(cancellations == 4, "Escape, B and Android Back cancel without repeating while held")
	_pad(JOY_BUTTON_B, true)
	Input.joy_connection_changed.emit(0, false)
	if Input.get_connected_joypads().is_empty():
		_check(handler.last_device != handler.GAMEPAD, "Disconnect removes stale pad prompts")
	_pad(JOY_BUTTON_B, true)
	_pad(JOY_BUTTON_B, false)
	_check(cancellations == 6, "Disconnect clears the held state for the next controller")
	if failures == 0:
		print("PASS MenuInputTest")
	quit(0 if failures == 0 else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _touch(position: Vector2, pressed: bool, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 3
	event.position = position
	event.pressed = pressed
	event.canceled = canceled
	root.push_input(event, true)


func _key(code: Key, pressed: bool, echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = pressed
	event.echo = echo
	root.push_input(event, true)


func _pad(button: JoyButton, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = pressed
	root.push_input(event, true)
