extends Node
## Modal cancel and direct touch for a menu using Godot's normal Control focus.

signal device_changed(device: StringName)
signal cancel_requested

const KEYBOARD_MOUSE := &"keyboard_mouse"
const GAMEPAD := &"gamepad"
const TOUCH := &"touch"
const STICK_ENTER := 0.65
const STICK_EXIT := 0.35
const TOUCH_SLOP := 18.0

var last_device: StringName = TOUCH if OS.has_feature("mobile") else KEYBOARD_MOUSE

var _touch_buttons: Array[BaseButton] = []
var _touch_button: BaseButton
var _touch_index := -1
var _touch_origin := Vector2.ZERO
var _held_sticks: Dictionary[Vector2i, bool] = {}
var _held_cancel_pads: Dictionary[int, bool] = {}
var _held_accept_pads: Dictionary[Vector2i, bool] = {}
var _added_pad_accept: InputEventJoypadButton


func _enter_tree() -> void:
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	var pad_accept := InputEventJoypadButton.new()
	pad_accept.device = -1
	pad_accept.button_index = JOY_BUTTON_A
	if not InputMap.action_has_event(&"ui_accept", pad_accept):
		_added_pad_accept = pad_accept
		InputMap.action_add_event(&"ui_accept", pad_accept)


func _exit_tree() -> void:
	Input.joy_connection_changed.disconnect(_on_joy_connection_changed)
	if _added_pad_accept != null:
		InputMap.action_erase_event(&"ui_accept", _added_pad_accept)
		_added_pad_accept = null


func register_touch_button(button: BaseButton) -> void:
	if not _touch_buttons.has(button):
		_touch_buttons.append(button)


func clear_touch() -> void:
	_touch_button = null
	_touch_index = -1


func _input(event: InputEvent) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			_set_device(TOUCH)
		_handle_touch(event)
	elif event is InputEventScreenDrag:
		if event.index == _touch_index:
			get_viewport().set_input_as_handled()
			if not _is_tap(event.position):
				_touch_button = null
	elif event is InputEventKey:
		if event.pressed and not event.echo:
			_set_device(KEYBOARD_MOUSE)
		if event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			if event.pressed and not event.echo:
				cancel_requested.emit()
		elif event.echo and event.is_action(&"ui_accept"):
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		_set_device(KEYBOARD_MOUSE)
	elif event is InputEventMouseMotion and event.relative.length_squared() >= 4.0:
		_set_device(KEYBOARD_MOUSE)
	elif event is InputEventJoypadButton:
		if event.pressed:
			_set_device(GAMEPAD)
		if event.button_index == JOY_BUTTON_B:
			get_viewport().set_input_as_handled()
			if not event.pressed:
				_held_cancel_pads.erase(event.device)
			elif not _held_cancel_pads.has(event.device):
				_held_cancel_pads[event.device] = true
				cancel_requested.emit()
		elif event.is_action(&"ui_accept"):
			var button := Vector2i(event.device, event.button_index)
			if not event.pressed:
				_held_accept_pads.erase(button)
			elif _held_accept_pads.has(button):
				get_viewport().set_input_as_handled()
			else:
				_held_accept_pads[button] = true
	elif event is InputEventJoypadMotion:
		if event.axis not in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
			return
		var axis := Vector2i(event.device, event.axis)
		var strength := absf(event.axis_value)
		if strength <= STICK_EXIT:
			_held_sticks.erase(axis)
		elif strength >= STICK_ENTER and not _held_sticks.has(axis):
			_held_sticks[axis] = true
			_set_device(GAMEPAD)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_inside_tree() and is_processing_input():
		cancel_requested.emit()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		clear_touch()
		_held_cancel_pads.clear()
		_held_accept_pads.clear()
		_held_sticks.clear()


func _set_device(device: StringName) -> void:
	if device != last_device:
		last_device = device
		device_changed.emit(device)


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		return
	if last_device == GAMEPAD and Input.get_connected_joypads().is_empty():
		_set_device(TOUCH if OS.has_feature("mobile") else KEYBOARD_MOUSE)
	_held_cancel_pads.erase(device)
	for button: Vector2i in _held_accept_pads.keys():
		if button.x == device:
			_held_accept_pads.erase(button)
	for axis: Vector2i in _held_sticks.keys():
		if axis.x == device:
			_held_sticks.erase(axis)


func _handle_touch(event: InputEventScreenTouch) -> void:
	if event.index == _touch_index and (not event.pressed or event.canceled):
		get_viewport().set_input_as_handled()
		var button := _touch_button
		var activate := not event.canceled and _is_tap(event.position)
		clear_touch()
		if activate:
			if button.focus_mode != Control.FOCUS_NONE:
				button.grab_focus()
			if button.toggle_mode:
				button.button_pressed = not button.button_pressed
			button.pressed.emit()
	elif event.pressed and not event.canceled and _touch_index == -1:
		for i in range(_touch_buttons.size() - 1, -1, -1):
			var button := _touch_buttons[i]
			if not is_instance_valid(button):
				_touch_buttons.remove_at(i)
			elif _contains(button, event.position):
				_touch_button = button
				_touch_index = event.index
				_touch_origin = event.position
				get_viewport().set_input_as_handled()
				break


func _is_tap(position: Vector2) -> bool:
	return position.distance_squared_to(_touch_origin) <= TOUCH_SLOP * TOUCH_SLOP \
		and _contains(_touch_button, position)


func _contains(button: BaseButton, position: Vector2) -> bool:
	if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled:
		return false
	if not _contains_point(button, position):
		return false
	var parent := button.get_parent()
	while parent != null and parent != get_viewport():
		if parent is Control and parent.clip_contents and not _contains_point(parent, position):
			return false
		parent = parent.get_parent()
	return true


func _contains_point(control: Control, position: Vector2) -> bool:
	var local_position := control.get_global_transform_with_canvas().affine_inverse() * position
	return Rect2(Vector2.ZERO, control.size).has_point(local_position)
