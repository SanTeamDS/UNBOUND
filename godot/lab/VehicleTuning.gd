extends ColorRect

const Hud = preload("res://lab/Hud.gd")
const Print = preload("res://lab/SettingsPrint.gd")
const Field := preload("SettingField.gd")
const INK := Color("141310")
const PAPER := Color("fff0df")
const ORANGE := Color("ff4815")
const PAPER_MID := Color("f3dcc8")
const SAVE_PATH := "user://vehicle_tuning.cfg"
const GROUPS := {
	"ШИНЫ": [
		["grip", "Общее сцепление", 0.4, 2.5, 0.01, "%.2f"],
		["front_grip", "Сцепление передней оси", 0.5, 1.8, 0.01, "%.2f"],
		["rear_grip", "Сцепление задней оси", 0.5, 1.8, 0.01, "%.2f"],
		["front_bar", "Давление спереди", 1.2, 3.5, 0.05, "%.2f бар"],
		["rear_bar", "Давление сзади", 1.2, 3.5, 0.05, "%.2f бар"],
		["load_sensitivity", "Чувствительность к нагрузке", 0, 0.25, 0.01, "%.2f"],
	],
	"ТРАНСМИССИЯ": [
		["mass_kg", "Масса автомобиля", 900, 2600, 10, "%.0f кг"],
		["power_scale", "Мощность двигателя", 0.1, 3, 0.01, "%.2f x"],
		["final_drive", "Главная пара", 2, 6, 0.01, "%.2f"],
		["reverse_ratio", "Передача заднего хода", 1, 5.5, 0.01, "%.2f"],
		["gear1", "1-я передача", 1, 5.5, 0.01, "%.2f"],
		["gear2", "2-я передача", 0.8, 4.5, 0.01, "%.2f"],
		["gear3", "3-я передача", 0.6, 3.5, 0.01, "%.2f"],
		["gear4", "4-я передача", 0.5, 3.0, 0.01, "%.2f"],
		["gear5", "5-я передача", 0.4, 2.5, 0.01, "%.2f"],
		["gear6", "6-я передача", 0.3, 2.0, 0.01, "%.2f"],
	],
	"ПОДВЕСКА": [
		["gravity_scale", "Масштаб гравитации", 0.2, 2, 0.01, "%.2f x"],
		["com_height", "Высота центра масс", 0.2, 1.2, 0.01, "%.2f м"],
		["front_hz", "Жёсткость пружин спереди", 1, 3, 0.01, "%.2f Гц"],
		["rear_hz", "Жёсткость пружин сзади", 1, 3, 0.01, "%.2f Гц"],
		["damping", "Демпфирование", 0.2, 1.5, 0.01, "%.2f"],
		["travel", "Ход подвески", 0.03, 0.2, 0.005, "%.3f м"],
		["anti_roll", "Жёсткость стабилизаторов", 0, 30000, 100, "%.0f Н/м"],
		["front_roll_share", "Доля крена спереди", 0.1, 0.9, 0.01, "%.2f"],
	],
	"ТОРМОЗА И РУЛЬ": [
		["steering_deg", "Угол поворота руля", 15, 50, 1, "%.0f°"],
		["rack_scale", "Отклик руля", 0.3, 2.5, 0.01, "%.2f x"],
		["brake_torque", "Сила рабочего тормоза", 500, 10000, 10, "%.0f Н·м"],
		["front_bias", "Баланс тормозов вперёд", 0.35, 0.85, 0.01, "%.2f"],
		["handbrake_torque", "Сила ручника", 0, 9000, 50, "%.0f Н·м"],
		["handbrake_bias", "Баланс ручника вперёд", 0, 1, 0.01, "%.2f"],
		["drag", "Аэродинамическое сопротивление", 0, 2, 0.01, "%.2f"],
	],
	"ПОМОЩНИКИ": [
		["differential_type", "Тип дифференциала", 0, 2, 1, "%.0f (0/1/2)"],
		["diff_power_lock", "Блокировка под тягой", 0, 0.45, 0.01, "%.2f"],
		["diff_coast_lock", "Блокировка на сбросе", 0, 0.45, 0.01, "%.2f"],
		["aid_abs", "ABS", 0, 1, 1, "%.0f"],
		["aid_tcs", "Антипробуксовка (TCS)", 0, 1, 1, "%.0f"],
		["aid_esc", "Стабилизация (ESC)", 0, 1, 1, "%.0f"],
	],
}
const HINTS := [
	"Настройте сцепление и давление в шинах отдельно для каждой оси.",
	"Изменяйте массу, главную пару и каждую передачу. Больший коэффициент даёт разгон, но укорачивает передачу.",
	"Настройте центр масс, пружины, демпфирование и стабилизаторы. Изменения применяются сразу.",
	"Распределите усилие тормозов и ручника по осям, затем настройте руль и сопротивление.",
	"Настройте дифференциал и электронные помощники. Профиль сохраняется отдельно для каждой машины.",
]
const FIELD_HINTS := {
	"mass_kg": "Масса влияет на разгон, торможение и инерцию автомобиля.",
	"final_drive": "Главная пара меняет тягу на всех передачах и максимальную скорость.",
	"handbrake_bias": "0% — ручник только сзади; увеличение значения добавляет торможение передней оси.",
	"front_bias": "Баланс рабочего тормоза. Слишком большое значение может блокировать передние колёса.",
	"com_height": "Низкий центр масс уменьшает крены и риск опрокидывания.",
	"travel": "Больший ход лучше поглощает неровности, но замедляет реакцию кузова.",
	"differential_type": "Тип дифференциала: открытый, ограниченного скольжения или заблокированный.",
	"diff_power_lock": "Степень блокировки под тягой. Больше значения помогают передавать мощность.",
	"diff_coast_lock": "Степень блокировки на сбросе газа и входе в поворот.",
	"aid_abs": "ABS не даёт колёсам полностью заблокироваться при торможении.",
	"aid_tcs": "TCS уменьшает пробуксовку ведущих колёс при разгоне.",
	"aid_esc": "ESC помогает стабилизировать автомобиль при заносе.",
}
var lab
var car
var model: String
var defaults := {}
var sliders := {}
var reset_buttons := {}
var readouts := {}
var control_profile: Node
var nav_index := 0
var nav_axis_held := false
var definitions := {}
var pages: Array[Control] = []
var tabs: Array[Button] = []
var selected := 0
var status: Label
var tires: Label
var done: Button
var from_menu := false
var previous_focus: Control
var mouse_mode := Input.MOUSE_MODE_VISIBLE
var panel: PanelContainer
var stack: VBoxContainer
var content_scroll: ScrollContainer
var content: VBoxContainer
var backdrop: ColorRect
var poster: Control
var frame: HBoxContainer

func setup(host: Node) -> void:
	lab = host
	control_profile = get_node_or_null("/root/ControlProfile")
	car = host.car
	model = ["Sport", "Hatch", "Offroad"][host.vehicle_id]
	name = "VehicleTuning"
	process_mode = PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color(INK, 0.72)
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
	if key == "mass_kg":
		return float(car.spec.mass_kg)
	if key == "handbrake_bias":
		return float(car.get_meta("handbrake_front_bias", 0.0))
	if key == "aid_abs":
		return 1.0 if car.abs_enabled else 0.0
	if key == "aid_tcs":
		return 1.0 if car.tcs_enabled else 0.0
	if key == "aid_esc":
		return 1.0 if car.stability_enabled else 0.0
	if key == "reverse_ratio":
		return float(car.spec.ratios[0]) if car.spec.ratios.size() > 0 else 0.0
	if key.begins_with("gear"):
		var index := int(key.trim_prefix("gear"))
		return float(car.spec.ratios[index]) if index >= 1 and index < car.spec.ratios.size() else 0.0
	match key:
		"front_grip": return car.axle_grip.x
		"rear_grip": return car.axle_grip.y
		"front_bar": return car.cold_pressure[0]
		"rear_bar": return car.cold_pressure[1]
		"front_hz": return car.spec.frequency.x
		"rear_hz": return car.spec.frequency.y
		"power_scale", "gravity_scale", "rack_scale": return float(car.get(key))
		_: return float(car.spec.get(key))

func _refresh_payload() -> void:
	var passengers := 0
	var cargo_kg := 0
	if is_instance_valid(lab) and "menu" in lab and is_instance_valid(lab.menu):
		passengers = int(lab.menu.state.get("passengers", 0))
		if lab.menu.has_method("_value"):
			cargo_kg = int(lab.menu._value("cargo"))
	car.set_payload(passengers, cargo_kg)

func _change(value: float, key: String) -> void:
	match key:
		"mass_kg":
			car.spec.mass_kg = value
			_refresh_payload()
		"reverse_ratio":
			if car.spec.ratios.size() > 0:
				car.spec.ratios[0] = value
		"gear1", "gear2", "gear3", "gear4", "gear5", "gear6":
			var index := int(key.trim_prefix("gear"))
			if index < car.spec.ratios.size():
				car.spec.ratios[index] = value
		"handbrake_bias":
			car.set_meta("handbrake_front_bias", clampf(value, 0.0, 1.0))
		"aid_abs": car.abs_enabled = value >= 0.5
		"aid_tcs": car.tcs_enabled = value >= 0.5
		"aid_esc": car.stability_enabled = value >= 0.5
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
	if not sliders.has(key): return
	var value := _read(key)
	var definition: Array = definitions[key]
	var option: Field = sliders[key]
	var index := clampi(roundi((value - float(definition[2])) / float(definition[4])), 0, option.item_count - 1)
	option.select(index)
	option._move(index)
	if readouts.get(key) and is_instance_valid(readouts[key]):
		readouts[key].text = definition[5] % value
		readouts[key].modulate = Color.WHITE if is_equal_approx(value, defaults[key]) else Hud.ORANGE

func _tire_info() -> void:
	var text := PackedStringArray()
	for i in [0,2]:
		var a = car.wheels[i].condition
		var b = car.wheels[i+1].condition
		text.append("%.0f °C   /   %.2f бар" % [(a.temperature_c + b.temperature_c)*0.5, (a.pressure_bar + b.pressure_bar)*0.5])
	tires.text = "Перед   " + text[0] + "       Зад   " + text[1]

func _paper_box(fill: Color, radius := 8) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.corner_radius_top_left = radius
	style.corner_radius_top_right = radius
	style.corner_radius_bottom_left = radius
	style.corner_radius_bottom_right = radius
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style

func _button(parent: Control, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size = Vector2(0,42)
	button.add_theme_font_size_override("font_size",16)
	button.add_theme_color_override("font_color",PAPER)
	button.add_theme_color_override("font_hover_color",INK)
	button.add_theme_color_override("font_pressed_color",INK)
	button.add_theme_stylebox_override("normal",_paper_box(INK,6))
	button.add_theme_stylebox_override("hover",_paper_box(Color("ff9767"),6))
	button.add_theme_stylebox_override("pressed",_paper_box(ORANGE,6))
	button.add_theme_stylebox_override("focus",_paper_box(ORANGE,6))
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _panel_rect(viewport: Vector2) -> Rect2:
	var margin_x := clampf(viewport.x * 0.045, 24.0, 72.0)
	var margin_y := clampf(viewport.y * 0.04, 18.0, 40.0)
	var width := minf(1540.0, maxf(320.0, viewport.x - margin_x * 2.0))
	var height := minf(760.0, maxf(300.0, viewport.y - margin_y * 2.0))
	return Rect2((viewport - Vector2(width,height)) * 0.5, Vector2(width,height))

func _layout_panel(for_size := Vector2.ZERO) -> void:
	if not is_instance_valid(panel): return
	var viewport := get_viewport_rect().size if for_size == Vector2.ZERO else for_size
	var rect := _panel_rect(viewport)
	panel.set_anchors_preset(PRESET_CENTER)
	panel.offset_left = -rect.size.x * 0.5
	panel.offset_right = rect.size.x * 0.5
	panel.offset_top = -rect.size.y * 0.5
	panel.offset_bottom = rect.size.y * 0.5
	if is_instance_valid(poster):
		poster.visible = viewport.x >= 1140.0
		poster.custom_minimum_size.x = minf(440.0, viewport.x * 0.29)

func _build() -> void:
	status = Label.new()
	tires = Label.new()
	done = Button.new()
	backdrop = ColorRect.new()
	backdrop.color = PAPER
	backdrop.mouse_filter = MOUSE_FILTER_IGNORE
	backdrop.draw.connect(Print.grain.bind(backdrop))
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	panel = PanelContainer.new()
	add_child(panel)
	_layout_panel()
	resized.connect(_layout_panel)
	panel.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
	frame = HBoxContainer.new()
	frame.add_theme_constant_override("separation",18)
	panel.add_child(frame)
	stack = VBoxContainer.new()
	stack.size_flags_horizontal = SIZE_EXPAND_FILL
	stack.size_flags_vertical = SIZE_EXPAND_FILL
	frame.add_child(stack)
	stack.add_theme_constant_override("separation",10)
	poster = Control.new()
	poster.custom_minimum_size = Vector2(280, 0)
	poster.size_flags_vertical = SIZE_EXPAND_FILL
	poster.mouse_filter = MOUSE_FILTER_IGNORE
	poster.draw.connect(Print.plate.bind(poster))
	frame.add_child(poster)
	var heading := HBoxContainer.new()
	stack.add_child(heading)
	heading.add_child(Print.brand())
	var title := Label.new()
	title.text = "НАСТРОЙКА ФИЗИКИ    /    " + model
	title.add_theme_font_size_override("font_size",42)
	title.add_theme_color_override("font_color",INK)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.add_child(title)
	var profile := Label.new()
	profile.text = model
	profile.add_theme_color_override("font_color",INK)
	profile.add_theme_font_size_override("font_size",15)
	heading.add_child(profile)
	var bar := GridContainer.new()
	bar.columns = GROUPS.size()
	stack.add_child(bar)
	bar.add_theme_constant_override("separation",8)
	content_scroll = ScrollContainer.new()
	content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content_scroll.follow_focus = true
	content_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	content_scroll.custom_minimum_size.y = 120
	stack.add_child(content_scroll)
	content = VBoxContainer.new()
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation",8)
	content_scroll.add_child(content)
	for group in GROUPS:
		var tab := _button(bar,group,_select.bind(tabs.size()))
		tab.size_flags_horizontal = SIZE_EXPAND_FILL
		tab.toggle_mode = true
		tab.custom_minimum_size.y = 46
		Print.tab_style(tab)
		tabs.append(tab)
		var page := VBoxContainer.new()
		content.add_child(page)
		page.size_flags_vertical = SIZE_EXPAND_FILL
		page.hide()
		pages.append(page)
	_build_page(0)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.y = 48
	status.modulate = PAPER
	var status_box := _paper_box(INK,6)
	status_box.content_margin_left = 16
	status_box.content_margin_right = 16
	status.add_theme_stylebox_override("normal",status_box)
	stack.add_child(status)
	var info := HBoxContainer.new()
	stack.add_child(info)
	tires.size_flags_horizontal = SIZE_EXPAND_FILL
	tires.modulate = ORANGE
	info.add_child(tires)
	_button(info,"Сбросить износ шин",_renew).custom_minimum_size.x = 174
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation",8)
	stack.add_child(actions)
	_button(actions,"Сохранить профиль",_save).custom_minimum_size.x = 145
	_button(actions,"Загрузить профиль",_load_profile).custom_minimum_size.x = 145
	_button(actions,"Сбросить параметры",_restore).custom_minimum_size.x = 172
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	actions.add_child(spacer)
	actions.add_child(done)
	done.custom_minimum_size = Vector2(210,46)
	done.add_theme_stylebox_override("normal",_paper_box(ORANGE,6))
	done.add_theme_stylebox_override("hover",_paper_box(Color("ff9767"),6))
	done.add_theme_color_override("font_color",INK)
	done.pressed.connect(close)


func _row(page: Control, field: Array) -> void:
	var key: String = field[0]
	var card := PanelContainer.new()
	card.custom_minimum_size.y = 52
	var card_style := _paper_box(Color("f8e6d7"),2)
	card_style.border_width_left = 4
	card_style.border_color = ORANGE
	card.add_theme_stylebox_override("panel",card_style)
	page.add_child(card)
	var row := HBoxContainer.new()
	row.size_flags_vertical = SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation",14)
	card.add_child(row)
	var title := Label.new()
	title.text = field[1]
	title.custom_minimum_size.x = 240
	title.add_theme_color_override("font_color",INK)
	row.add_child(title)
	var slider: Field = Field.new()
	slider.configure(title, false)
	var count := int(round((float(field[3]) - float(field[2])) / float(field[4]))) + 1
	for i in count:
		var value := float(field[2]) + float(field[4]) * i
		slider.add_item(field[5] % value)
	slider.item_selected.connect(func(index: int):
		_change(float(field[2]) + float(field[4]) * index, key))
	row.add_child(slider)
	sliders[key] = slider
	readouts[key] = null
	var undo := _button(row,"↺",_change.bind(defaults[key],key))
	reset_buttons[key] = undo
	undo.custom_minimum_size.x = 44
	undo.tooltip_text = "Сбросить к значению по умолчанию: " + (field[5] % defaults[key])
	var hint: String = FIELD_HINTS.get(key, "Изменение применяется к текущему автомобилю и сохраняется в профиле.")
	slider.tooltip_text = hint
	title.tooltip_text = hint
	slider.mouse_entered.connect(func(): status.text = hint)
	slider.focus_entered.connect(func(): status.text = hint)
	title.mouse_entered.connect(func(): status.text = hint)

func _select(index: int) -> void:
	selected = index
	_build_page(index)
	for i in pages.size():
		pages[i].visible = index == i
		tabs[i].set_pressed_no_signal(index == i)
	status.text = HINTS[index]

func _build_page(index: int) -> void:
	if index < 0 or index >= pages.size() or pages[index].get_child_count() > 0:
		return
	var page := pages[index]
	var group: String = GROUPS.keys()[index]
	page.add_child(Print.group_title(group))
	for field in GROUPS[group]:
		_row(page,field)
		_refresh(field[0])

func _renew() -> void:
	for wheel in car.wheels:
		wheel.condition.reset()
	_tire_info()
	status.text = "Износ шин сброшен. Давление и состояние обновлены."

func _restore() -> void:
	for key in defaults:
		_change(defaults[key],key)
	status.text = "Параметры сброшены к значениям по умолчанию."

func _save() -> void:
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(SAVE_PATH) and cfg.load(SAVE_PATH) != OK:
		status.text = "Не удалось прочитать профиль. Сохранение отменено."
		return
	for key in defaults:
		cfg.set_value(model,key,_read(key))
	status.text = "Профиль сохранён для " + model + "." if cfg.save(SAVE_PATH) == OK else "Не удалось сохранить профиль."

func _load_profile() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK or not cfg.has_section(model):
		status.text = "Для " + model + " нет сохранённого профиля."
		return
	for key in defaults:
		var value = cfg.get_value(model,key,defaults[key])
		if (value is float or value is int) and is_finite(value):
			_change(clampf(value,definitions[key][2],definitions[key][3]), key)
	status.text = "Профиль загружен: " + model + "."

func open() -> void:
	if visible or not lab.is_node_ready() or lab.radial.visible: return
	from_menu = lab.menu.visible
	if from_menu:
		if lab.menu.editing or lab.menu.confirmation.visible or lab.menu.comparing: return
		if lab.menu.bindings and lab.menu.bindings.pending!="": return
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
	done.text = "Назад в меню" if from_menu else "Закрыть   F6"
	show()
	_focus_first()

func close() -> void:
	if not visible: return
	hide()
	Input.mouse_mode = mouse_mode
	if from_menu:
		lab.menu.show()
		if is_instance_valid(previous_focus): previous_focus.grab_focus()
	else:
		lab.pause_game(false)

func _focusables() -> Array[Control]:
	var result:Array[Control]=[]
	if not tabs.is_empty(): result.append_array(tabs)
	for field in GROUPS.values()[selected]:
		var key:String=field[0]
		if sliders.has(key): result.append(sliders[key])
		if reset_buttons.has(key): result.append(reset_buttons[key])
	return result

func _focus_first() -> void:
	var fields:=_focusables()
	nav_index=0
	if not sliders.is_empty() and not GROUPS.values()[selected].is_empty():
		var first_key:String=GROUPS.values()[selected][0][0]
		if sliders.has(first_key):
			nav_index=fields.find(sliders[first_key])
	fields[nav_index].grab_focus() if not fields.is_empty() else tabs[selected].grab_focus()

func _move_focus(delta:int) -> void:
	var fields:=_focusables()
	if fields.is_empty(): return
	nav_index=posmod(nav_index+delta,fields.size())
	fields[nav_index].grab_focus()

func _active_control() -> Control:
	var focus:=get_viewport().gui_get_focus_owner()
	return focus if focus else (_focusables()[nav_index] if not _focusables().is_empty() else null)

func _activate_control() -> void:
	var focus:=_active_control()
	if focus is Field:
		if focus.binary: focus.choose(1-focus.selected)
		else: focus.show_popup()
	elif focus is BaseButton:
		focus.pressed.emit()

func _change_active(delta:int) -> void:
	var focus:=_active_control()
	if focus is Field: focus.step(delta)
	elif focus in tabs: _select(posmod(tabs.find(focus)+(1 if delta>0 else -1),tabs.size()))

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_F6 or event.physical_keycode == KEY_F6):
		if visible: close()
		else: open()
		get_viewport().set_input_as_handled()
		return
	if not visible: return
	if event is InputEventJoypadMotion:
		if event.axis == JOY_AXIS_LEFT_Y:
			if absf(event.axis_value)<0.35: nav_axis_held=false
			elif not nav_axis_held and absf(event.axis_value)>.65:
				nav_axis_held=true; _move_focus(1 if event.axis_value>0 else -1)
		elif event.axis == JOY_AXIS_LEFT_X and absf(event.axis_value)>.65: _change_active(1 if event.axis_value>0 else -1)
		return
	if event is InputEventJoypadButton and event.pressed:
		if control_profile and control_profile.event_matches(event,"pause"): close()
		elif event.button_index == JOY_BUTTON_B: close()
		elif event.button_index == JOY_BUTTON_A: _activate_control()
		elif event.button_index == JOY_BUTTON_DPAD_UP: _move_focus(-1)
		elif event.button_index == JOY_BUTTON_DPAD_DOWN: _move_focus(1)
		elif event.button_index == JOY_BUTTON_DPAD_LEFT: _change_active(-1)
		elif event.button_index == JOY_BUTTON_DPAD_RIGHT: _change_active(1)
		elif event.button_index == JOY_BUTTON_LEFT_SHOULDER: _select(posmod(selected-1,tabs.size()))
		elif event.button_index == JOY_BUTTON_RIGHT_SHOULDER: _select(posmod(selected+1,tabs.size()))
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var code: Key = event.keycode if event.keycode else event.physical_keycode
		match code:
			KEY_ESCAPE: close()
			KEY_ENTER,KEY_KP_ENTER,KEY_SPACE: _activate_control()
			KEY_UP: _move_focus(-1)
			KEY_DOWN: _move_focus(1)
			KEY_LEFT: _change_active(-1)
			KEY_RIGHT: _change_active(1)
			KEY_PAGEUP: _select(posmod(selected-1,tabs.size()))
			KEY_PAGEDOWN: _select(posmod(selected+1,tabs.size()))
			_: return
		get_viewport().set_input_as_handled()
