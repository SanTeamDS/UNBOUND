extends ColorRect

const Hud = preload("res://lab/Hud.gd")
const SAVE_PATH := "user://vehicle_tuning.cfg"
const GROUPS := {
	"Шины": [
		["grip", "Общее сцепление", 0.4, 2.5, 0.01, "%.2f"],
		["front_grip", "Сцепление спереди", 0.5, 1.8, 0.01, "× %.2f"],
		["rear_grip", "Сцепление сзади", 0.5, 1.8, 0.01, "× %.2f"],
		["front_bar", "Давление спереди", 1.2, 3.5, 0.05, "%.2f бар"],
		["rear_bar", "Давление сзади", 1.2, 3.5, 0.05, "%.2f бар"],
		["load_sensitivity", "Влияние нагрузки", 0, 0.25, 0.01, "%.2f"],
	],
	"Двигатель": [
		["power_scale", "Мощность двигателя", 0.1, 3, 0.01, "× %.2f"],
		["coast_torque", "Торможение двигателем", 0, 120, 1, "%.0f Н·м"],
		["final_drive", "Главная передача", 2, 6, 0.01, "%.2f"],
		["shift_duration", "Время переключения", 0.04, 0.4, 0.01, "%.2f с"],
		["diff_power_lock", "Блокировка под тягой", 0, 0.45, 0.01, "%.2f"],
		["diff_coast_lock", "Блокировка на сбросе", 0, 0.45, 0.01, "%.2f"],
	],
	"Шасси": [
		["gravity_scale", "Гравитация машины", 0.2, 2, 0.01, "× %.2f"],
		["front_hz", "Пружины спереди", 1, 3, 0.01, "%.2f Гц"],
		["rear_hz", "Пружины сзади", 1, 3, 0.01, "%.2f Гц"],
		["damping", "Демпфирование", 0.2, 1.5, 0.01, "%.2f"],
		["anti_roll", "Стабилизатор", 0, 30000, 100, "%.0f Н/м"],
		["front_roll_share", "Доля передней оси", 0.1, 0.9, 0.01, "%.2f"],
	],
	"Руль и тормоза": [
		["steering_deg", "Максимальный выворот", 15, 50, 1, "%.0f°"],
		["rack_scale", "Скорость поворота руля", 0.3, 2.5, 0.01, "× %.2f"],
		["brake_torque", "Тормозной момент", 500, 10000, 10, "%.0f Н·м"],
		["front_bias", "Доля передних тормозов", 0.35, 0.85, 0.01, "%.2f"],
		["handbrake_torque", "Ручной тормоз", 0, 9000, 50, "%.0f Н·м"],
		["drag", "Сопротивление воздуха", 0, 2, 0.01, "%.2f"],
	],
}
const HINTS := [
	"Давление задаётся на холодных шинах. Коэффициенты осей умножаются на общее сцепление.",
	"Мощность масштабирует момент во всём диапазоне оборотов. Помощники остаются активны по настройкам.",
	"Гравитация действует только на машину. Доля передней оси задаёт распределение жёсткости стабилизатора.",
	"Скорость руля задаёт темп движения рейки. На скорости выворот может ограничивать помощник.",
]
var lab
var car
var model: String
var defaults := {}
var sliders := {}
var readouts := {}
var definitions := {}
var pages: Array[Control] = []
var tabs: Array[Button] = []
var selected := 0
var status := Label.new()
var tires := Label.new()
var done := Button.new()
var from_menu := false
var previous_focus: Control
var mouse_mode := Input.MOUSE_MODE_VISIBLE

func setup(host: Node) -> void:
	lab = host
	car = host.car
	model = ["Sport", "Hatch", "Offroad"][host.vehicle_id]
	name = "VehicleTuning"
	process_mode = PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color("050b13b8")
	hide()
	for group in GROUPS.values():
		for field in group:
			definitions[field[0]] = field
			defaults[field[0]] = _read(field[0])

func csv_header() -> String:
	var header := ""
	for group in GROUPS.values():
		for field in group:
			header += ",tune_" + field[0]
	return header

func csv_values() -> String:
	var row := ""
	for key in definitions:
		row += ",%.4f" % _read(key)
	return row

func _read(key: String) -> float:
	match key:
		"front_grip": return car.axle_grip.x
		"rear_grip": return car.axle_grip.y
		"front_bar": return car.cold_pressure[0]
		"rear_bar": return car.cold_pressure[1]
		"front_hz": return car.spec.frequency.x
		"rear_hz": return car.spec.frequency.y
		"power_scale", "gravity_scale", "rack_scale": return car.get(key)
		_: return car.spec.get(key)

func _change(value: float, key: String) -> void:
	match key:
		"front_grip": car.axle_grip.x = value
		"rear_grip": car.axle_grip.y = value
		"front_bar", "rear_bar":
			var axle := 0 if key == "front_bar" else 1
			car.cold_pressure[axle] = value
			for i in range(axle * 2, axle * 2 + 2):
				car.wheels[i].condition.set_cold_pressure(value)
			_tire_info()
		"front_hz": car.spec.frequency.x = value
		"rear_hz": car.spec.frequency.y = value
		"power_scale", "gravity_scale", "rack_scale": car.set(key, value)
		_: car.spec.set(key, value)
	_refresh(key)
	status.text = HINTS[selected]

func _refresh(key: String) -> void:
	var value := _read(key)
	sliders[key].set_value_no_signal(value)
	readouts[key].text = definitions[key][5] % value
	readouts[key].modulate = Color.WHITE if is_equal_approx(value, defaults[key]) else Hud.ORANGE

func _tire_info() -> void:
	var text := PackedStringArray()
	for i in [0,2]:
		var a = car.wheels[i].condition
		var b = car.wheels[i+1].condition
		text.append("%.0f °C   /   %.2f бар" % [(a.temperature_c + b.temperature_c)*0.5, (a.pressure_bar + b.pressure_bar)*0.5])
	tires.text = "Перед   " + text[0] + "       Зад   " + text[1]

func _button(parent: Control, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size = Vector2(0,42)
	button.add_theme_font_size_override("font_size",16)
	button.add_theme_stylebox_override("normal",Hud.box(Color("243446"),8))
	button.add_theme_stylebox_override("hover",Hud.box(Color("344b62"),8))
	button.add_theme_stylebox_override("pressed",Hud.box(Color("4a3728"),8))
	button.add_theme_color_override("font_pressed_color",Hud.ORANGE)
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _build() -> void:
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_preset(PRESET_CENTER)
	panel.offset_left = -456
	panel.offset_right = 456
	panel.offset_top = -322
	panel.offset_bottom = 322
	var box := Hud.box(Color("101923fc"),20)
	box.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel",box)
	var stack := VBoxContainer.new()
	panel.add_child(stack)
	stack.add_theme_constant_override("separation",10)
	var title := Label.new()
	title.text = "Настройка физики    /    " + model
	title.add_theme_font_size_override("font_size",26)
	stack.add_child(title)
	var bar := HBoxContainer.new()
	stack.add_child(bar)
	bar.add_theme_constant_override("separation",8)
	for group in GROUPS:
		var tab := _button(bar,group,_select.bind(tabs.size()))
		tab.size_flags_horizontal = SIZE_EXPAND_FILL
		tab.toggle_mode = true
		tabs.append(tab)
		var page := VBoxContainer.new()
		stack.add_child(page)
		page.size_flags_vertical = SIZE_EXPAND_FILL
		pages.append(page)
		for field in GROUPS[group]:
			_row(page,field)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.y = 48
	status.modulate = Color("b0c1d4")
	stack.add_child(status)
	var info := HBoxContainer.new()
	stack.add_child(info)
	tires.size_flags_horizontal = SIZE_EXPAND_FILL
	tires.modulate = Hud.BLUE
	info.add_child(tires)
	_button(info,"Новые шины",_renew).custom_minimum_size.x = 174
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation",8)
	stack.add_child(actions)
	_button(actions,"Сохранить",_save).custom_minimum_size.x = 145
	_button(actions,"Загрузить",_load_profile).custom_minimum_size.x = 145
	_button(actions,"Сбросить всё",_restore).custom_minimum_size.x = 172
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	actions.add_child(spacer)
	actions.add_child(done)
	done.custom_minimum_size = Vector2(210,46)
	done.add_theme_stylebox_override("normal",Hud.box(Hud.ORANGE,9))
	done.add_theme_color_override("font_color",Hud.INK)
	done.pressed.connect(close)

func _row(page: Control, field: Array) -> void:
	var key: String = field[0]
	var row := HBoxContainer.new()
	row.size_flags_vertical = SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation",14)
	page.add_child(row)
	var title := Label.new()
	title.text = field[1]
	title.custom_minimum_size.x = 240
	row.add_child(title)
	var slider := HSlider.new()
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	slider.size_flags_vertical = SIZE_SHRINK_CENTER
	slider.custom_minimum_size.y = 36
	slider.min_value = field[2]
	slider.max_value = field[3]
	slider.step = field[4]
	slider.add_theme_stylebox_override("grabber_area",Hud.box(Hud.ORANGE,4))
	slider.add_theme_stylebox_override("grabber_area_highlight",Hud.box(Hud.ORANGE,4))
	slider.value_changed.connect(_change.bind(key))
	row.add_child(slider)
	sliders[key] = slider
	var value := Label.new()
	value.custom_minimum_size.x = 118
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	readouts[key] = value
	var undo := _button(row,"↺",_change.bind(defaults[key],key))
	undo.custom_minimum_size.x = 44
	undo.tooltip_text = "Вернуть " + (field[5] % defaults[key])

func _select(index: int) -> void:
	selected = index
	for i in pages.size():
		pages[i].visible = index == i
		tabs[i].set_pressed_no_signal(index == i)
	status.text = HINTS[index]

func _renew() -> void:
	for wheel in car.wheels:
		wheel.condition.reset()
	_tire_info()
	status.text = "Установлены новые холодные шины. Выбранное давление сохранено."

func _restore() -> void:
	for key in defaults:
		_change(defaults[key],key)
	status.text = "Заводские параметры восстановлены. Износ и нагрев шин сохранены."

func _save() -> void:
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(SAVE_PATH) and cfg.load(SAVE_PATH) != OK:
		status.text = "Ошибка чтения профиля. Файл оставлен без изменений."
		return
	for key in defaults:
		cfg.set_value(model,key,_read(key))
	status.text = "Профиль сохранён для " + model + ". Загрузка вручную." if cfg.save(SAVE_PATH) == OK else "Ошибка сохранения."

func _load_profile() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK or not cfg.has_section(model):
		status.text = "Для " + model + " пока нет сохранённого профиля."
		return
	for key in defaults:
		var value = cfg.get_value(model,key,defaults[key])
		if (value is float or value is int) and is_finite(value):
			_change(clampf(value,definitions[key][2],definitions[key][3]), key)
	status.text = "Загружен профиль " + model + "."

func open() -> void:
	if visible or not lab.is_node_ready() or lab.radial.visible: return
	from_menu = lab.menu.visible
	if from_menu:
		if lab.menu.editing or lab.menu.confirmation.visible: return
		previous_focus = get_viewport().gui_get_focus_owner()
		lab.menu.pad_direction = Vector2i.ZERO
		lab.menu.held.clear()
		lab.menu.hide()
	else:
		if get_tree().paused: return
		if "session" in lab and (lab.modal or lab.resetting or lab.session.state not in ["foot","drive"]): return
		lab.pause_game(true)
	mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if pages.is_empty(): _build()
	for key in defaults: _refresh(key)
	_tire_info()
	_select(selected)
	done.text = "К настройкам" if from_menu else "Продолжить   F6"
	show()
	tabs[selected].grab_focus()

func close() -> void:
	if not visible: return
	hide()
	Input.mouse_mode = mouse_mode
	if from_menu:
		lab.menu.show()
		if is_instance_valid(previous_focus): previous_focus.grab_focus()
	else:
		lab.pause_game(false)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_F6 or event.physical_keycode == KEY_F6):
		if visible: close()
		else: open()
	elif visible and (event.is_action_pressed("ui_cancel") or (event is InputEventJoypadButton and event.pressed and event.button_index in [JOY_BUTTON_B,JOY_BUTTON_START])):
		close()
	else: return
	get_viewport().set_input_as_handled()

func _exit_tree()->void:
	# These controls are allocated lazily by _build; unopened per-car
	# panels must clean up their unparented nodes.
	for item:Control in [status,tires,done]:
		if is_instance_valid(item) and item.get_parent()==null:item.free()
