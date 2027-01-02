extends Control

const Motion := preload("res://game/ui/shell/MenuMotion.gd")

signal resume_requested
signal settings_requested
signal maps_requested
signal home_requested

const BreakoutStyle := preload("res://game/ui/shell/BreakoutStyle.gd")
const MenuInput := preload("res://game/ui/shell/MenuInput.gd")
const MenuNavigator := preload("res://game/ui/shell/MenuNavigator.gd")
const INK := Color("#141310")
const ORANGE := Color("#ff4815")
const PAPER := Color("#fff0df")
const SOFT_ORANGE := Color("#ffc9a9")

var _controls: MenuInput
var _navigator := MenuNavigator.new()
var stats := preload("res://game/services/SessionStats.gd").new()
var _statistics := preload("res://game/ui/shell/Statistics.gd").new()
var _stats_button: Button
var _shade := ColorRect.new()
var _sheet := PanelContainer.new()
var _title := Label.new()
var _hint := Label.new()
var _actions: VBoxContainer
var _confirm: VBoxContainer
var _resume_button: Button
var _settings_button: Button
var _maps_button: Button
var _stay_button: Button
var _buttons: Array[Button] = []
var _entrance: Tween
var _previous_quit_on_back := true
var _open := false
var _held_start: Dictionary[int, bool] = {}


func _init() -> void:
	process_mode = PROCESS_MODE_WHEN_PAUSED
	hide()


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_shade.color = Color(INK, 0.72)
	_shade.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_shade)
	_shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	center.add_child(_sheet)
	_sheet.custom_minimum_size.x = 480
	_sheet.resized.connect(func() -> void: _sheet.pivot_offset = _sheet.size / 2.0)
	var paper := StyleBoxFlat.new()
	paper.bg_color = PAPER
	paper.border_color = ORANGE
	paper.border_width_top = 6
	paper.content_margin_left = 32
	paper.content_margin_right = 32
	paper.content_margin_top = 19
	paper.content_margin_bottom = 22
	_sheet.add_theme_stylebox_override("panel", paper)

	var column := VBoxContainer.new()
	column.mouse_filter = MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 13)
	_sheet.add_child(column)
	_style_label(_title, 51, true)
	column.add_child(_title)

	# Both pages fill a common space so the modal stays in the same position.
	_navigator.custom_minimum_size = Vector2(0, 318)
	column.add_child(_navigator)
	_actions = _page()
	_resume_button = _button(_actions, "Resume", "Продолжить", resume_requested.emit)
	_settings_button = _button(_actions, "Settings", "Настройки", settings_requested.emit)
	_stats_button = _button(_actions, "Statistics", "Статистика", _show_stats)
	_maps_button = _button(_actions, "Maps", "Сменить карту", maps_requested.emit)
	var home := _button(_actions, "Home", "В главное меню", _show_confirmation)
	_link_focus([_resume_button, _settings_button, _stats_button, _maps_button, home])
	add_child(_statistics)
	_statistics.back.pressed.connect(_back)
	_buttons.append(_statistics.back)

	_confirm = _page()
	var warning := Label.new()
	warning.text = "Текущая сессия будет потеряна."
	_style_label(warning, 23)
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	warning.custom_minimum_size.y = 63
	_confirm.add_child(warning)
	_stay_button = _button(_confirm, "Stay", "Остаться", _navigator.pop_screen)
	var leave := _button(_confirm, "Leave", "В главное меню", home_requested.emit)
	_link_focus([_stay_button, leave])

	_style_label(_hint, 17)
	_hint.custom_minimum_size.y = 24
	column.add_child(_hint)
	_navigator.screen_changed.connect(_show_page)
	Input.joy_connection_changed.connect(_on_joy_connection_changed)


func open(device: StringName = &"", focus_settings := false, focus_maps := false) -> void:
	if _open:
		return
	_open = true
	_previous_quit_on_back = get_tree().quit_on_go_back
	get_tree().quit_on_go_back = false
	show()
	_controls = MenuInput.new()
	if device != &"":
		_controls.last_device = device
	for button in _buttons:
		_controls.register_touch_button(button)
	_controls.cancel_requested.connect(_back)
	_controls.device_changed.connect(_update_hint)
	add_child(_controls)
	_update_hint(_controls.last_device)
	var initial_focus := _resume_button
	if focus_settings:
		initial_focus = _settings_button
	elif focus_maps:
		initial_focus = _maps_button
	_navigator.push_screen(_actions, initial_focus)
	_shade.modulate.a = 0.0
	_sheet.modulate.a = 0.0
	_sheet.scale = Vector2(0.94, 0.94)
	_entrance = create_tween().set_parallel()
	_entrance.tween_property(_shade, "modulate:a", 1.0, 0.17)
	_entrance.tween_property(_sheet, "modulate:a", 1.0, 0.19)
	_entrance.tween_property(_sheet, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func close() -> void:
	if not _open:
		return
	_open = false
	get_tree().quit_on_go_back = _previous_quit_on_back
	if _entrance != null:
		_entrance.kill()
	_held_start.clear()
	_statistics.hide()
	_sheet.show()
	_navigator.clear()
	remove_child(_controls)
	_controls.queue_free()
	_controls = null
	hide()


func _exit_tree() -> void:
	if _open:
		get_tree().quit_on_go_back = _previous_quit_on_back


func _input(event: InputEvent) -> void:
	if not _open:
		return
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton and event.button_index == JOY_BUTTON_START:
		get_viewport().set_input_as_handled()
		if not event.pressed:
			_held_start.erase(event.device)
		elif not _held_start.has(event.device):
			_held_start[event.device] = true
			_back()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_held_start.clear()


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if not connected:
		_held_start.erase(device)


func _show_stats() -> void:
	_controls.clear_touch()
	_sheet.hide()
	_statistics.present(stats)


func _back() -> void:
	if _statistics.visible:
		_controls.clear_touch()
		_statistics.hide()
		_sheet.show()
		_stats_button.grab_focus()
		Motion.fade(_sheet)
		return
	if _open and not _navigator.request_back():
		resume_requested.emit()


func _show_confirmation() -> void:
	_navigator.push_screen(_confirm, _stay_button)


func _show_page(page: Control) -> void:
	_controls.clear_touch()
	if page != null:
		Motion.cascade(page)
		_title.text = "Выйти из сессии?" if page == _confirm else "ПАУЗА"


func _update_hint(device: StringName) -> void:
	_statistics.back.text = "Назад" + {MenuInput.KEYBOARD_MOUSE:"    Esc", MenuInput.GAMEPAD:"    B", MenuInput.TOUCH:""}[device]
	_hint.text = {
		MenuInput.KEYBOARD_MOUSE: "Enter   Выбрать     Esc   Назад",
		MenuInput.GAMEPAD: "A   Выбрать     B   Назад",
		MenuInput.TOUCH: "",
	}[device]


func _page() -> VBoxContainer:
	var page := VBoxContainer.new()
	page.mouse_filter = MOUSE_FILTER_IGNORE
	page.add_theme_constant_override("separation", 6)
	page.hide()
	_navigator.add_child(page)
	page.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	return page


func _style_label(label: Label, font_size: int, title := false) -> void:
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", BreakoutStyle.font(title))
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", INK)


func _button(page: VBoxContainer, id: String, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.name = id
	button.text = caption
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size.y = 58
	button.add_theme_font_override("font", BreakoutStyle.font(true))
	button.add_theme_font_size_override("font_size", 29)
	for state in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color.TRANSPARENT if state == "normal" else (SOFT_ORANGE if state == "hover" else ORANGE)
		style.content_margin_left = 19
		style.content_margin_right = 19
		style.skew = Vector2(0.32, 0)
		button.add_theme_stylebox_override(state, style)
	for state in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, INK)
	page.add_child(button)
	Motion.new().attach(button)
	button.pressed.connect(action)
	_buttons.append(button)
	return button


func _link_focus(buttons: Array[Button]) -> void:
	for index in buttons.size():
		var button := buttons[index]
		var previous := buttons[posmod(index - 1, buttons.size())]
		var next := buttons[(index + 1) % buttons.size()]
		button.focus_neighbor_top = button.get_path_to(previous)
		button.focus_neighbor_bottom = button.get_path_to(next)
		button.focus_previous = button.focus_neighbor_top
		button.focus_next = button.focus_neighbor_bottom
