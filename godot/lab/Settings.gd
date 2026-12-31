extends Control

const Hud = preload("res://lab/Hud.gd")
const Vehicle = preload("res://vehicles/unbound/core/VehicleController.gd")
const VERSION := 2
const MODES := ["Комфорт","Спорт","Дрифт","Normal"]
const MODE_HINTS := [
	"Плавная тяга, мягкий руль и ранние переключения.",
	"Быстрый отклик, точный руль и поздние переключения.",
	"Дозируемая тяга и свободное контрруление в заносе.",
	"Сбалансированная тяга и стандартные переключения.",
]
const AID_NAMES := ["ABS","TCS","ESC","Контрруль","Руль","Занос","Ручник","Передача","Старт","AWD"]
const LEGACY_PATH := "user://settings.cfg"
const CUSTOM := 7
const ULTRA_PLUS := 8
var mobile := OS.has_feature("mobile") or RenderingServer.get_current_rendering_method() == "mobile"
var profile_path: String:
	get: return "user://settings_mobile.cfg" if mobile else "user://settings_pc.cfg"
var PATH: String:
	get:
		if not FileAccess.file_exists(profile_path) and FileAccess.file_exists(LEGACY_PATH):
			return LEGACY_PATH
		return profile_path
const NAMES := ["Телефон · Экономия","Телефон · Баланс","Телефон · Качество","ПК · Низкий","ПК · Средний","ПК · Высокий","ПК · Ультра","Пользовательский","ПК · Ультра+"]
const PROFILE_KEYS := ["fps","scale","aa","shadow","distance","split","ao","ssr","glow","soft","lod","coat"]
const PROFILES := [
	[0,1,1,0,0,0,0,0,0,0,0,0],
	[2,3,2,1,0,1,0,0,0,0,1,0],
	[2,3,3,2,2,1,0,0,1,0,2,1],
	[5,2,1,1,1,1,0,0,0,0,1,0],
	[5,3,3,3,1,2,1,0,0,0,3,1],
	[5,3,3,3,2,2,1,1,1,0,3,1],
	[5,3,3,3,3,2,2,1,1,1,3,1],
	[], # Custom settings never overwrite user choices.
	[5,3,3,3,5,2,2,1,1,1,3,1]]
const ADVANCED := ["gi","ssil","probe","fog","auto_exposure","motion_blur","color_grade"]
const FORWARD_ONLY := ["ao","ssr","soft","filter","sharpness"] + ADVANCED
const CATEGORIES := {
	"Экран":["fps","vsync","stats","scale","adaptive","filter","sharpness","aa","fov"],
	"Графика":["lod","af","city_density","city_detail","surface_detail","finish","coat","dirt","mirrors"],
	"Освещение":["night","shadow","distance","split","soft","contact","gi","ssil","ao","probe","ssr"],
	"Эффекты":["weather","wipers","weather_fx","fog","tracks"],
	"Постобработка":["exposure","auto_exposure","glow","color_grade","motion_blur"],
	"Управление":["steering","touch","left","size","opacity","sens","motion","steer","return","deadzone","trigger_zone","bumpers","telemetry"],
	"Помощники":["aid_abs","aid_tcs","aid_esc","aid_counter","aid_speed","aid_drift","aid_parking","aid_shift","aid_start","aid_split"],
	"Звук":["engine_volume","road_volume","effects_volume"],
	"Автомобиль":["vehicle","passengers","cargo","drive","manual","ackermann"],
}
const DETAILS := {
	"gi":"Отражённый свет окрашивает соседние поверхности.",
	"ssil":"Добавляет рассеянный свет от видимых объектов.",
	"probe":"Отражает окружение на лаке и металле.",
	"fog":"Свет рассеивается в объёме тумана.",
	"auto_exposure":"Адаптирует яркость при въезде в тень.",
	"motion_blur":"Размывает движение. Выключите для чёткой картинки.",
	"color_grade":"Корректирует оттенки и контраст сцены.",
	"finish":"Меняет качество отделки кузова.",
	"surface_detail":"Уточняет фактуру поверхностей вблизи.",
	"dirt":"Задаёт степень загрязнения кузова.",
	"af":"Сохраняет чёткость дороги под острым углом.",
	"scale":"Масштаб 3D не меняет чёткость интерфейса.",
	"adaptive":"Снижает разрешение при нехватке времени кадра.",
	"filter":"FSR 1 работает ниже 100%. FSR 2 заменяет сглаживание до 100% включительно.",
	"sharpness":"Усиливает контуры после реконструкции FSR.",
	"aa":"MSAA сглаживает края, TAA уменьшает мерцание в движении.",
	"shadow":"Большая карта делает край тени чётче.",
	"distance":"Дальние тени снижают плотность деталей вблизи.",
	"split":"Каскады повышают чёткость ближних теней.",
	"soft":"Смягчает тени вдали от объекта.",
	"ao":"Затемняет углы и участки под предметами.",
	"ssr":"Отражает объекты, которые видны на экране.",
	"mirrors":"Дополнительные ракурсы в салоне.",
	"lod":"Определяет детализацию удалённых моделей.",
	"weather_fx":"Управляет детализацией дождя и брызг.",
	"tracks":"Добавляет следы и дым при скольжении.",
	"exposure":"Повышает или снижает яркость кадра.",
	"glow":"Создаёт ореол вокруг ярких источников.",
	"fps":"Ограничение частоты кадров экономит заряд.",
	"vsync":"Синхронизация с экраном устраняет разрывы кадра.",
	"fov":"Широкий угол показывает больше окружения.",
}
const CATEGORY_HINTS := [
	"Задайте частоту кадров и качество изображения.",
	"Выберите детализацию машины и окружения.",
	"Настройте тени, отражения и рассеянный свет.",
	"Погода меняет видимость и сцепление с дорогой.",
	"Настройте яркость и цвет готового кадра.",
	"Настройте руль, камеру, геймпад и кнопки.",
	"«По режиму» следует выбранному стилю вождения.",
	"Громкость каждой группы меняется независимо.",
	"Смена машины или загрузки перезапускает заезд.",
]
const OFF_ON := ["Выкл.","Вкл."]
const LEVELS := [0,10,20,30,40,50,60,70,80,90,100]
# Every helper can follow the driving mode, be disabled, or use a selectable
# intervention strength.  The old first three values remain compatible with
# saved profiles and existing controller tests.
const AID := ["По режиму","Выкл.","Полностью","Мягко"]
const ROWS := {
	"city_density":["Плотность города",["Обычная","Высокая","Максимальная"]],
	"city_detail":["Детализация города",["Низкая","Средняя","Высокая"]],
	"gi":["Глобальное освещение",OFF_ON],
	"ssil":["Непрямой свет SSIL",OFF_ON],
	"probe":["Локальные отражения",OFF_ON],
	"fog":["Объёмный туман",OFF_ON],
	"auto_exposure":["Автоэкспозиция",OFF_ON],
	"motion_blur":["Размытие в движении",OFF_ON],
	"color_grade":["Цветокоррекция",OFF_ON],
	"finish":["Отделка кузова",["Базовая","Детальная","Максимальная"]],
	"surface_detail":["Фактура поверхностей",["Базовая","Детальная","Максимальная"]],
	"dirt":["Загрязнение",["Чисто","Лёгкое","Среднее","Сильное"]],
	"af":["Анизотропная фильтрация",["Выкл.","2×","4×","8×","16×"]],
	"night":["Время суток",["День","Ночь","Рассвет","Закат","Цикл"]],
	"weather":["Погода",["Сухо","После дождя","Дождь","Ливень"]],
	"wipers":["Дворники",["Авто","Выкл.","Медленно","Быстро"]],
	"weather_fx":["Эффекты погоды",["Минимум","Средние","Высокие"]],
	"fps":["Лимит FPS",[30,45,60,90,120,0]],
	"stats":["Счётчик FPS",OFF_ON],
	"scale":["Разрешение 3D",[50,70,85,100,125,150]],
	"adaptive":["Автонастройка",["Выкл.","Разрешение","Профиль и 3D"]],
	"aa":["Сглаживание",["Выкл.","FXAA","MSAA 2×","MSAA 4×","TAA"]],
	"shadow":["Карта теней",["Выкл.",1024,2048,4096]],
	"distance":["Дальность теней, м",[35,45,55,70,100,150]],
	"split":["Каскады",[1,2,4]],
	"ao":["SSAO",["Выкл.","Среднее","Высокое"]],
	"ssr":["Отражения SSR",OFF_ON],
	"glow":["Свечение",OFF_ON],
	"soft":["Мягкие тени PCSS",OFF_ON],
	"lod":["Детализация",["Минимум","Низкая","Средняя","Высокая"]],
	"coat":["Лак кузова",OFF_ON],
	"mirrors":["Зеркала в салоне",["Выкл.","Экономия","Высокое"]],
	"tracks":["Следы шин",["Выкл.","Следы","Следы и частицы"]],
	"filter":["Масштабирование",["Билинейное","FSR 1.0","FSR 2"]],
	"sharpness":["Резкость FSR",["Низкая","Средняя","Высокая","Максимальная"]],
	"vsync":["V-Sync",OFF_ON],
	"contact":["Тень под машиной",OFF_ON],
	"exposure":["Экспозиция",[0.85,1.0,1.12,1.25,1.4]],
	"fov":["Обзор по вертикали, °",[42,45,47,50,55,60]],
	"sens":["Скорость обзора",[0.5,0.75,1.0,1.25,1.5,2.0]],
	"motion":["Динамика камеры",LEVELS],
	"engine_volume":["Двигатель и выхлоп",LEVELS],
	"road_volume":["Дорога и ветер",LEVELS],
	"effects_volume":["Скольжение и удары",LEVELS],
	"passengers":["Пассажиры · по 75 кг",[0,1,2,3]],
	"cargo":["Груз в багажнике, кг",[0,30,60,90,120,150,200,250,300]],
	"vehicle":["Автомобиль при продолжении",["Sport · RWD","Hatch · FWD","Offroad · AWD"]],
	"drive":["Режим вождения",MODES],
	"aid_abs":["ABS · антиблокировка",AID],
	"aid_tcs":["TCS · контроль тяги",AID],
	"aid_esc":["ESC · стабилизация",AID],
	"aid_counter":["Контрруление",AID],
	"aid_speed":["Адаптивный руль",AID],
	"aid_drift":["Самовыравнивание в заносе",AID],
	"aid_parking":["Ослабление ручника",AID],
	"aid_shift":["Удержание передачи в заносе · АКПП",AID],
	"aid_start":["Смягчение старта",AID],
	"aid_split":["Смещение тяги назад · AWD",AID],
	"telemetry":["Телеметрия  ·  F3",["Выкл.","Динамика","Колёса"]],
	"manual":["Коробка передач",["Автомат","Ручная"]],
	"steering":["Сенсорный руль",["Кнопки","Аналоговый"]],
	"touch":["Сенсорные кнопки",["Авто","Показывать","Скрыть с геймпадом"]],
	"left":["Леворукая раскладка",OFF_ON],
	"size":["Размер кнопок",[0.7,0.85,1.0,1.15,1.3]],
	"opacity":["Видимость кнопок",[0.35,0.55,0.76,1.0]],
	"ackermann":["Геометрия Аккермана",[0,25,50,75,100]],
	"steer":["Скорость руля",[2.0,3.2,4.5,6.0]],
	"return":["Возврат руля",[3.0,5.5,7.5,10.0]],
	"deadzone":["Мёртвая зона стиков",[0.05,0.1,0.14,0.2,0.3]],
	"trigger_zone":["Мёртвая зона курков",[0.0,0.03,0.05,0.1,0.15]],
	"bumpers":["Кнопки LB / RB",["Дворники / дальний","Тормоз / газ"]]}
var pad_rows: Array[Node] = []
var picker := ColorRect.new()
var items := ItemList.new()
var editing: OptionButton
var confirmation := ColorRect.new()
var choices: Array[Button] = []
var return_focus: Control
var held := {}
var pad_direction := Vector2i.ZERO
var pad_delay := 0.0
var pad_info := Label.new()
var lab: Node
var stats := preload("res://lab/FrameStats.gd").new()
const DEFAULTS := {
	"city_density":1,"city_detail":2,
	"gi":0,"ssil":0,"probe":0,"fog":0,"auto_exposure":0,"motion_blur":0,"color_grade":0,
	"finish":1,"surface_detail":1,"dirt":0,"af":2,
	"aid_abs":0,"aid_tcs":0,"aid_esc":0,"aid_counter":0,"aid_speed":0,"aid_drift":0,"aid_parking":0,"aid_shift":0,"aid_start":0,"aid_split":0,
	"wipers":0,"adaptive":0,"mirrors":1,
	"night":0,"weather":0,"weather_fx":1,
	"motion":10,"engine_volume":8,"road_volume":7,"effects_volume":8,
	"vehicle":0,"passengers":0,"cargo":0,"drive":0,"telemetry":0,"manual":0,"steering":0,"tracks":2,"stats":0,"filter":1,"sharpness":2,
	"vsync":1,"contact":1,"exposure":2,"fov":2,"sens":2,"touch":0,
	"left":0,"size":2,"opacity":2,"steer":1,"ackermann":4,"return":1,"deadzone":2,"trigger_zone":2,"bumpers":0
}
var state := DEFAULTS.duplicate()
var before: Dictionary
var previous_lights := false
var previous_water := 0.0
var previous_cycle_night := false
var previous_phase := 0.0
var previous_high := false
var controls := {}
var scroll: ScrollContainer
var load_info := Label.new()
var csv := CheckButton.new()
var preset := OptionButton.new()
var forward := RenderingServer.get_current_rendering_method()=="forward_plus"
var default_profile := 1 if mobile else 4
var category := OptionButton.new()
var pages: Array[VBoxContainer] = []
var last_focus := {}
var info := Label.new()
var compare := Button.new()
var draft: Dictionary
var comparing := false
var active_key := ""
var assist_heading := Label.new()
var replaced_realism := false

func setup(scene: Node) -> void:
	lab = scene
	# Conservative first launch. Let measured GPU times guide later adjustments.
	var ram: int = OS.get_memory_info().get("physical", -1)
	if (ram > 0 and ram <= (4 if mobile else 8) * 1073741824) or OS.get_processor_count() <= 4:
		default_profile = 0 if mobile else 3
	elif forward and not mobile and ram >= 16 * 1073741824 and OS.get_processor_count() >= 8 and RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
		default_profile = 5
	_reset_state()
	stats.hide()
	lab.hud.add_child(stats)
	process_mode = PROCESS_MODE_WHEN_PAUSED
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	hide()
	var cfg := ConfigFile.new()
	var source := PATH
	if cfg.load(source)==OK:
		_restore(cfg, source == LEGACY_PATH)
	_build()
	_apply()
	if replaced_realism:
		_show_migration()
	if lab.car.has_method("set_payload"):
		lab.car.set_payload(state.passengers, _value("cargo"))
	if get_tree().get_meta("resume_csv", false):
		get_tree().remove_meta("resume_csv")
		lab.telemetry.toggle_recording()

func _restore(cfg: ConfigFile, legacy := false) -> void:
	var version = cfg.get_value("lab","version",0)
	if version not in [1,VERSION]:
		return
	replaced_realism = version == 1 and cfg.get_value("lab","drive",-1) == 3
	var saved = cfg.get_value("lab","preset",-1)
	var standard: bool = saved is int and saved >= 0 and saved < PROFILES.size() and saved != CUSTOM
	var migrate: bool = legacy and standard and (saved < 3) != mobile
	var keys := state.keys()
	if migrate:
		_reset_state()
		keys = ["stats","night","weather","wipers","fov"]
		for section in ["Управление","Помощники","Звук","Автомобиль"]:
			keys.append_array(CATEGORIES[section])
	for key in keys:
		var value = cfg.get_value("lab",key,state[key])
		var limit: int = NAMES.size()-1 if key=="preset" else ROWS[key][1].size()-1
		if value is int and value>=0 and value<=limit:
			state[key] = value
	if standard and not migrate:
		# Presets used to inherit forced V-Sync. Preserve custom choices.
		if not mobile and not cfg.has_section_key("lab","presentation_v2"):
			state.vsync = 0
		var limit: int = state.fps
		_profile(saved)
		if state.adaptive == 2 and cfg.has_section_key("lab","fps"):
			state.fps = limit

func _profile(index: int) -> void:
	if index == CUSTOM or index < 0 or index >= PROFILES.size():
		return
	if index == ULTRA_PLUS and not forward:
		index = default_profile
	state.preset = index
	for key in ADVANCED:
		state[key] = int(index == ULTRA_PLUS and key != "motion_blur")
	state.city_detail = [0,1,2,0,1,2,2,0,2][index]
	state.finish = [0,0,1,0,1,2,2,0,2][index]
	state.surface_detail = [0,1,1,0,1,2,2,0,2][index]
	state.af = [1,2,3,2,3,4,4,0,4][index]
	state.dirt = 0
	state.filter = 1 if forward else 0
	state.sharpness = 2
	state.weather_fx = [0,1,2,0,1,2,2,0,2][index]
	state.mirrors = [0,1,1,0,1,2,2,0,2][index]
	for i in PROFILES[index].size():
		state[PROFILE_KEYS[i]] = PROFILES[index][i]

func choose_profile(index: int) -> void:
	if index != CUSTOM and index >= 0 and index < PROFILES.size() and state.adaptive == 2 and state.preset != index:
		var limit: int = state.fps
		_profile(index)
		state.fps = limit
		_apply()

func _build() -> void:
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_and_offsets_preset(PRESET_CENTER_RIGHT)
	panel.offset_left = -558
	panel.offset_right = -20
	panel.offset_top = -348
	panel.offset_bottom = 348
	var style := Hud.box(Color("101923fa"),20)
	style.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel",style)
	var stack := VBoxContainer.new()
	panel.add_child(stack)
	stack.add_theme_constant_override("separation",7)
	var title := Label.new()
	title.text = "Настройки  ·  " + ("Телефон" if mobile else "ПК") + ("  /  Forward+" if forward else "  /  Mobile")
	title.add_theme_font_size_override("font_size",22)
	var heading := HBoxContainer.new()
	stack.add_child(heading)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.add_child(title)
	if lab.has_method("open_tuning") and lab.car.has_method("set_command"):
		var tuning := Button.new()
		tuning.text = "Физика" if OS.has_feature("mobile") else "Физика   F6"
		tuning.custom_minimum_size.x = 130
		tuning.pressed.connect(lab.open_tuning)
		heading.add_child(tuning)
	var tabs := HBoxContainer.new()
	stack.add_child(tabs)
	for name_key in CATEGORIES:
		category.add_item(name_key)
	category.size_flags_horizontal = SIZE_EXPAND_FILL
	category.item_selected.connect(_section)
	for step in [-1,1]:
		var arrow := Button.new()
		arrow.text = "‹" if step < 0 else "›"
		arrow.custom_minimum_size = Vector2(58,46)
		arrow.pressed.connect(_step_section.bind(step))
		tabs.add_child(arrow)
		if step < 0: tabs.add_child(category)
	var bar := HBoxContainer.new()
	stack.add_child(bar)
	preset.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_child(preset)
	bar.add_child(compare)
	compare.text = "Показать до"
	compare.custom_minimum_size.x = 154
	compare.pressed.connect(_compare)
	preset.custom_minimum_size.y = 46
	for n in NAMES: preset.add_item(n)
	preset.set_item_disabled(CUSTOM,true)
	preset.set_item_disabled(ULTRA_PLUS,not forward)
	preset.item_selected.connect(func(i: int): _profile(i); _apply())
	scroll = ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	stack.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(body)
	for section in CATEGORIES:
		var list := VBoxContainer.new()
		pages.append(list)
		body.add_child(list)
		_build_rows(list, CATEGORIES[section])
	info.custom_minimum_size.y = 68
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_font_size_override("font_size", 15)
	info.modulate = Hud.ORANGE
	stack.add_child(info)
	_build_actions(stack)
	add_child(picker)
	picker.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	picker.color = Color.TRANSPARENT
	picker.resized.connect(_place_list)
	scroll.get_v_scroll_bar().value_changed.connect(_place_list.unbind(1), CONNECT_DEFERRED)
	picker.hide()
	picker.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_finish_pick(false))
	picker.add_child(items)
	var background := Hud.box(Color("152231"),6)
	background.set_content_margin_all(6)
	background.set_border_width_all(2)
	background.border_color = Color("849db4")
	items.add_theme_stylebox_override("panel",background)
	items.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
	var highlight := Hud.box(Hud.ORANGE,4)
	for slot in ["selected","selected_focus","hovered_selected","hovered_selected_focus"]:
		items.add_theme_stylebox_override(slot,highlight)
	items.add_theme_color_override("font_color",Color.WHITE)
	items.add_theme_color_override("font_selected_color",Color("101923"))
	items.add_theme_color_override("font_hovered_selected_color",Color("101923"))
	items.mouse_force_pass_scroll_events = false
	items.gui_input.connect(_hover_item)
	items.add_theme_constant_override("v_separation",16)
	items.add_theme_font_size_override("font_size",20)
	items.item_clicked.connect(func(index: int, _pos: Vector2, button: int):
		if button == MOUSE_BUTTON_LEFT and not items.is_item_disabled(index):
			items.select(index)
			_finish_pick(true))
	for row in pad_rows:
		if row is OptionButton:
			row.gui_input.connect(_field_input.bind(row))
	_build_confirmation()
	_section(CATEGORIES.size() - 1)

func _field_input(event: InputEvent, option: OptionButton) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		option.accept_event()
		_begin_pick(option)

func _hover_item(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.relative != Vector2.ZERO:
		var index := items.get_item_at_position(event.position, true)
		if index >= 0 and not items.is_item_disabled(index):
			pad_direction = Vector2i.ZERO
			items.select(index)
			if editing == controls.get("drive"): _describe_mode(index)

func _build_confirmation() -> void:
	add_child(confirmation)
	confirmation.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	confirmation.color = Color(0,0,0,0.6)
	confirmation.hide()
	var center := CenterContainer.new()
	confirmation.add_child(center)
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	var style := Hud.box(Color("101923"),20)
	style.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel",style)
	center.add_child(panel)
	var stack := VBoxContainer.new()
	panel.add_child(stack)
	stack.add_theme_constant_override("separation",10)
	var title := Label.new()
	title.text = "Сохранить изменения?"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size",22)
	stack.add_child(title)
	for action in [["Применить и выйти",_save],["Отменить изменения",_cancel],["Продолжить настройку",_continue_editing]]:
		var button := Button.new()
		button.text = action[0]
		button.custom_minimum_size = Vector2(320,50)
		button.add_theme_stylebox_override("focus",preset.get_theme_stylebox("focus"))
		button.pressed.connect(action[1])
		stack.add_child(button)
		choices.append(button)

func _request_exit() -> void:
	pad_direction = Vector2i.ZERO
	if editing:
		_finish_pick(false)
	elif confirmation.visible:
		_continue_editing()
	elif (draft if comparing else state) == before and csv.button_pressed == lab.telemetry.recording:
		_cancel()
	else:
		return_focus = get_viewport().gui_get_focus_owner()
		confirmation.show()
		choices.back().grab_focus()

func _continue_editing() -> void:
	confirmation.hide()
	pad_direction = Vector2i.ZERO
	if return_focus and return_focus.is_visible_in_tree():
		return_focus.grab_focus()
	else:
		preset.grab_focus()

func _build_rows(list: VBoxContainer, order: Array) -> void:
	for key in order:
		if not lab.driver and key in ["drive","deadzone","trigger_zone","bumpers"]: continue
		if key == "aid_abs":
			assist_heading.custom_minimum_size.y = 42
			assist_heading.modulate = Hud.ORANGE
			list.add_child(assist_heading)
			var shortcuts := HBoxContainer.new()
			list.add_child(shortcuts)
			for i in 3:
				var button := Button.new()
				button.text = ["Сброс помощи","Все выкл.","Все вкл."][i]
				button.custom_minimum_size.y = 46
				button.size_flags_horizontal = SIZE_EXPAND_FILL
				button.pressed.connect(_all_assists.bind(i))
				shortcuts.add_child(button)
		if key == "deadzone":
			pad_info.modulate = Hud.ORANGE
			pad_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			list.add_child(pad_info)
			_pad_status()
			Input.joy_connection_changed.connect(_pad_status.unbind(2), CONNECT_DEFERRED)
			var hint := Label.new()
			hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			hint.text = "Левый стик — руль, правый — обзор. RT / LT — газ и тормоз. После остановки отпустите LT и нажмите снова для заднего хода.\nA — ручник, B — сброс удержанием, X — режим, Y — камера.\nКрестовина ↑ фары, ↓ аварийка, ← → поворотники. L3 — дворники, R3 — дальний. Start — пауза и продолжение."
			list.add_child(hint)
			hint.text += "\nВ ручном режиме LB / RB — передачи вниз / вверх. Если на них педали, переключайте крестовиной ← / →. В ручном режиме для заднего хода выберите R через N и нажмите газ."
		var row := HBoxContainer.new()
		list.add_child(row)
		var label := Label.new()
		label.text = ROWS[key][0]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(label)
		var option := OptionButton.new()
		option.custom_minimum_size = Vector2(192,45)
		row.add_child(option)
		for v in ROWS[key][1]:
			var percent: bool = key in ["scale","motion","ackermann"] or key.ends_with("_volume")
			option.add_item("Без лимита" if key=="fps" and v==0 else str(v)+("%" if percent else ""))
			if key=="scale" and v>100 and mobile:
				option.set_item_disabled(option.item_count-1,true)
		if key=="aa" and not forward: option.set_item_disabled(4,true)
		if key in FORWARD_ONLY and not forward:
			option.disabled = true
			label.text += "\nНужен Forward+"
		option.focus_entered.connect(_describe.bind(key))
		option.mouse_entered.connect(_describe.bind(key))
		label.mouse_entered.connect(_describe.bind(key))
		option.item_selected.connect(_change.bind(key))
		controls[key] = option
		if key == "cargo":
			load_info.modulate = Hud.ORANGE
			load_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			list.add_child(load_info)
		if key == "telemetry":
			csv.text = "Запись CSV  ·  F4  ·  до 5 минут"
			csv.custom_minimum_size.y = 48
			list.add_child(csv)

func _build_actions(stack: VBoxContainer) -> void:
	var actions := HBoxContainer.new()
	stack.add_child(actions)
	for action in [["Сброс",_defaults],["Отмена",_request_exit],["Продолжить",_request_exit]]:
		var button := Button.new()
		actions.add_child(button)
		button.text = action[0]
		button.custom_minimum_size.y = 50
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.pressed.connect(action[1])
		if button.text=="Продолжить":
			button.add_theme_stylebox_override("normal",Hud.box(Hud.ORANGE))
			button.add_theme_color_override("font_color",Hud.INK)

	# Keep controller traversal in layout order even when rows are offscreen.
	pad_rows = stack.find_children("*","BaseButton",true,false)
	pad_rows.erase(compare)
	pad_rows.append(compare)
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.border_color = Hud.ORANGE
	ring.set_border_width_all(3)
	ring.set_corner_radius_all(6)
	for row in pad_rows:
		row.add_theme_stylebox_override("focus",ring)

func _step_section(step: int) -> void:
	_section(posmod(category.selected + step, pages.size()))

func _section(index: int) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus and scroll.is_ancestor_of(focus):
		last_focus[category.selected] = focus
	category.select(index)
	for i in pages.size():
		pages[i].visible = i == index
	scroll.scroll_vertical = 0
	_describe("")
	if not is_visible_in_tree() or comparing: return
	var remembered: BaseButton = last_focus.get(index)
	if remembered and not remembered.disabled:
		remembered.grab_focus()
		return
	for key in CATEGORIES.values()[index]:
		if controls.has(key) and not controls[key].disabled:
			controls[key].grab_focus()
			return

func _describe(key: String) -> void:
	if editing and editing == controls.get("drive"):
		return
	active_key = key
	if comparing:
		info.text = "До изменений"
		return
	if key == "drive":
		_describe_mode(state.drive)
		return
	if key.begins_with("aid_"):
		info.text = assist_heading.text + "\n«По режиму» следует профилю. Ручной выбор сохраняется при смене режима."
		return
	var hint: String = DETAILS.get(key, CATEGORY_HINTS[category.selected])
	if key in FORWARD_ONLY and not forward:
		hint = "Доступно только в Forward+."
	elif key == "aa" and controls.aa.disabled:
		hint = "FSR 2 уже сглаживает изображение. Предыдущий режим вернётся при его отключении."
	elif key == "sharpness" and controls.sharpness.disabled:
		hint = "Выберите FSR 1 ниже 100% или FSR 2 до 100%."
	var score := 0
	for k in ["gi","ssil","ssr","probe","fog","soft","motion_blur"]:
		score += state[k] * 2
	score += state.shadow + state.ao + state.mirrors + maxi(0, state.scale - 2) * 2
	score += [0,0,1,2,1][state.aa] if not controls.aa.disabled else 1
	var cost := "низкая" if score <= 4 else ("средняя" if score <= 9 else ("высокая" if score <= 15 else "очень высокая"))
	info.text = "Нагрузка на GPU ≈ %s\n%s" % [cost, hint]

func _compare() -> void:
	if not comparing:
		draft = state.duplicate()
		# Compare the rendered scene without reverting controls, sound or payload.
		for page in range(5):
			for key in CATEGORIES.values()[page]:
				state[key] = before[key]
		state.preset = before.preset
	else:
		state = draft
	comparing = not comparing
	compare.text = "Показать после" if comparing else "Показать до"
	scroll.visible = not comparing
	preset.disabled = comparing
	_apply()
	compare.grab_focus()

func _pad_status() -> void:
	pad_direction = Vector2i.ZERO
	held.clear()
	var device: int = lab.driver.pad
	pad_info.text = "ГЕЙМПАД    /    " + (Input.get_joy_name(device) if device >= 0 else "Не подключён")

func open_assists() -> void:
	open()
	_section(CATEGORIES.keys().find("Помощники"))
	controls.aid_abs.grab_focus()
	# Wait for the hidden list to receive its final row sizes.
	await get_tree().process_frame
	await get_tree().process_frame
	if visible and controls.aid_abs.has_focus():
		scroll.scroll_vertical = maxi(0, controls.aid_abs.get_parent().position.y - 58)

func _all_assists(index: int) -> void:
	for key in CATEGORIES["Помощники"]:
		state[key] = index
		controls[key].select(index)
	_sync_assists()

func modified() -> bool:
	for key in CATEGORIES["Помощники"]:
		if state[key] != 0: return true
	return false

func mode_title(mode: int) -> String:
	return MODES[mode] + (" *" if modified() else "")

func _assist_summary(mode: int) -> String:
	var defaults := Vehicle.assist_defaults(mode)
	var enabled := PackedStringArray()
	var keys: Array = CATEGORIES["Помощники"]
	for i in keys.size():
		var key: String = keys[i]
		var choice: int = state[key]
		if (defaults[key.trim_prefix("aid_")] if choice == 0 else choice >= 2):
			enabled.append(AID_NAMES[i] + ("½" if choice == 3 else ""))
	return "Включены: " + ", ".join(enabled) if enabled.size() else "Все помощники выключены"

func _describe_mode(mode: int) -> void:
	info.text = MODE_HINTS[mode] + "\n" + _assist_summary(mode)

func _show_migration() -> void:
	var notice := Label.new()
	notice.name = "ModeMigration"
	notice.text = "«Реализм» заменён на Normal. Ручные настройки сохранены.\n" + _assist_summary(3)
	notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.mouse_filter = MOUSE_FILTER_IGNORE
	var style := Hud.box(Hud.INK)
	style.set_content_margin_all(12)
	notice.add_theme_stylebox_override("normal",style)
	lab.hud.add_child(notice)
	notice.set_anchors_and_offsets_preset(PRESET_CENTER_TOP)
	notice.offset_left = -330
	notice.offset_right = 330
	notice.offset_top = 110
	notice.offset_bottom = 196
	get_tree().create_timer(12,false).timeout.connect(notice.queue_free)

func _sync_assists() -> void:
	if lab.car.has_method("set_assists"):
		lab.car.set_assists(state)
	var defaults := Vehicle.assist_defaults(state.drive)
	for key in CATEGORIES["Помощники"]:
		var status: String = OFF_ON[int(defaults[key.trim_prefix("aid_")])]
		controls[key].set_item_text(0,"По режиму · " + status)
	assist_heading.text = MODES[state.drive] + ("  *  Помощники изменены" if modified() else "  ·  По режиму")
	if controls.has("drive"):
		for i in MODES.size():
			controls.drive.set_item_text(i,mode_title(i))
	lab.hud.mode_button.text = "     " + mode_title(state.drive)
	if active_key.begins_with("aid_") or active_key == "drive":
		_describe(active_key)

func _load_options() -> void:
	var model: int = state.vehicle
	var seats := 1 if model == 0 else 3
	var max_cargo: int = [2,5,8][model]
	state.passengers = mini(state.passengers, seats)
	state.cargo = mini(state.cargo, max_cargo)
	for key in ["passengers","cargo"]:
		var option: OptionButton = controls[key]
		var limit := seats if key == "passengers" else max_cargo
		for i in option.item_count:
			option.set_item_disabled(i, i > limit)
		option.select(state[key])
	var payload: int = state.passengers * 75 + _value("cargo")
	load_info.text = "Загрузка +%d кг · При изменении заезд начнётся заново" % payload

func _change(index: int,key: String) -> void:
	if key == "aa" and controls.aa.disabled: return
	state[key] = index
	if key.begins_with("aid_"):
		controls[key].select(index)
		_sync_assists()
		return
	if key == "drive":
		controls.drive.select(index)
		lab.apply_mode(index)
		_sync_assists()
		return
	if key == "ackermann":
		controls.ackermann.select(index)
		lab.car.ackermann = _value(key) * 0.01
		return
	if key == "telemetry":
		controls.telemetry.select(index)
		lab.telemetry.set_level(index)
		return
	if key in ["vehicle","passengers","cargo"]:
		controls[key].select(index)
		_load_options()
		return
	if key == "manual":
		controls.manual.select(index)
		lab.car.set_manual(index == 1)
		lab._read()
		return
	if key in ["night","weather","wipers"]:
		controls[key].select(index)
		lab.apply_weather()
		return
	if key.ends_with("_volume") or key == "motion":
		controls[key].select(index)
		_apply_feedback()
		if key == "road_volume":
			lab.apply_weather()
		return
	if key not in ["adaptive","drive","steering","tracks","stats","fov","sens","touch","left","size","opacity","steer","return","deadzone","trigger_zone","bumpers"]:
		state.preset = CUSTOM
	_apply()

func _reset_state() -> void:
	state = DEFAULTS.duplicate()
	state.vsync = int(mobile)
	_profile(default_profile)

func _defaults() -> void:
	if comparing: _compare()
	csv.button_pressed = false
	_reset_state()
	_apply()

func _value(key: String):
	return ROWS[key][1][state[key]]

func _apply_feedback() -> void:
	lab.camera_motion = _value("motion") * 0.01
	lab.vehicle_audio.set_levels(_value("engine_volume") * 0.01, _value("road_volume") * 0.01, _value("effects_volume") * 0.01)

func apply_scale(scale_3d: float) -> void:
	var vp := get_viewport()
	var temporal: bool = forward and state.filter == 2 and scale_3d <= 1.0
	var spatial: bool = forward and state.filter == 1 and scale_3d < 1.0
	controls.filter.disabled = not forward or (scale_3d > 1.0 and state.adaptive == 0)
	controls.sharpness.disabled = not (spatial or temporal)
	controls.aa.disabled = temporal
	# Retain the requested AA so adaptive scaling can cross native resolution.
	var aa: int = 0 if temporal else state.aa
	controls.aa.select(aa)
	if not temporal and not spatial:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.use_taa = aa == 4
	vp.msaa_3d = [0,0,1,2,0][aa]
	vp.screen_space_aa = 1 if aa == 1 else 0
	vp.scaling_3d_scale = scale_3d
	if temporal or spatial:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2 if temporal else Viewport.SCALING_3D_MODE_FSR
		# RCAS attenuation in stops, zero is sharpest.
		vp.fsr_sharpness = [2.0,1.0,0.5,0.0][state.sharpness]
	_describe(active_key)

func _apply() -> void:
	_load_options()
	_apply_feedback()
	stats.visible = bool(state.stats)
	if not forward:
		if state.aa==4: state.aa=3
		for k in FORWARD_ONLY: state[k]=0
	if mobile: state.scale = mini(state.scale, 3)
	preset.select(state.preset)
	for key in controls:
		controls[key].select(state[key])
	for key in ["distance","split","soft"]:
		controls[key].disabled = state.shadow==0 or (key=="soft" and not forward)
	Engine.max_fps = _value("fps")
	if DisplayServer.get_name()!="headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if state.vsync else DisplayServer.VSYNC_DISABLED)
	var scale_3d: float = _value("scale")*0.01
	apply_scale(scale_3d)
	get_viewport().mesh_lod_threshold = [4.0,2.0,1.0,0.5][state.lod]
	var sun: DirectionalLight3D = lab.get_node("Sun")
	sun.shadow_enabled = state.shadow>0
	if sun.shadow_enabled:
		RenderingServer.directional_shadow_atlas_set_size(_value("shadow"),true)
	sun.directional_shadow_max_distance = _value("distance")
	sun.directional_shadow_mode = state.split
	sun.directional_shadow_split_1 = 0.18 if state.split==2 else 0.32
	sun.directional_shadow_split_2 = 0.36
	sun.directional_shadow_split_3 = 0.64
	sun.directional_shadow_blend_splits = state.split>0
	sun.light_angular_distance = 0.6 if state.soft else 0.0
	var env: Environment = lab.get_node("World").environment
	env.tonemap_exposure = _value("exposure")
	env.glow_enabled = bool(state.glow)
	preload("res://lab/LightingQuality.gd").configure_contrast(env, sun, forward)
	if forward:
		env.ssao_enabled = state.ao>0
		env.ssao_intensity = 2.4 if state.ao==2 else 1.4
		env.ssr_enabled = bool(state.ssr)
	lab.get_node("Contact").visible = bool(state.contact)
	lab.get_node("Contact").mesh.material.set_shader_parameter("strength",0.36 if state.shadow else 0.72)
	lab.view.paint.set_shader_parameter("detailed",forward and state.lod == 3)
	lab.view.paint.set_shader_parameter("coat",0.85 if state.coat else 0.0)
	lab.base_fov = _value("fov")
	lab.camera.fov = lab.base_fov
	lab.sensitivity = _value("sens")
	lab.apply_mode(state.drive)
	if lab.car.has_method("set_assists"):
		lab.car.ackermann = _value("ackermann") * 0.01
	_sync_assists()
	lab.telemetry.set_level(state.telemetry)
	lab.apply_weather()
	lab.apply_quality(scale_3d, _value("fps"))
	if lab.tire_effects:
		lab.tire_effects.call("set_quality", state.tracks)
		lab.tire_effects.call("prewarm_selected")
	var driver: Node = lab.driver
	if lab.car.has_method("set_manual"):
		lab.car.set_manual(state.manual == 1)
	if driver and "force_touch" in driver:
		if driver.has_method("set_steering_mode"):
			driver.call("set_steering_mode", state.steering)
		driver.force_touch = state.touch == 1
		driver.hide_touch_with_pad = state.touch == 2
		driver.trigger_zone = _value("trigger_zone")
		driver.bumper_pedals = bool(state.bumpers)
		driver.left_handed = bool(state.left)
		driver.button_scale = _value("size")
		driver.opacity = _value("opacity")
		driver.steer_rate = _value("steer")
		driver.return_rate = _value("return")
		driver.deadzone = _value("deadzone")
		driver.call("_layout")
		driver.call("_refresh")

func open() -> void:
	if visible: return
	held.clear()
	pad_direction = Vector2i.ZERO
	csv.button_pressed = lab.telemetry.recording
	if lab.driver:
		_pad_status()
	before = state.duplicate()
	previous_lights = lab.headlights
	previous_water = lab.road_water
	previous_cycle_night = lab.cycle_night
	previous_high = lab.road_lights.high
	previous_phase = lab.get_node("Night").get_cycle_phase()
	lab.pause_game(true)
	show()
	_section(CATEGORIES.size() - 1)
	preset.grab_focus()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_APPLICATION_FOCUS_OUT]:
		pad_direction = Vector2i.ZERO
		held.clear()
	if what == NOTIFICATION_APPLICATION_PAUSED and visible:
		csv.button_pressed = false

func _begin_pick(option: OptionButton) -> void:
	if option.disabled or confirmation.visible or editing: return
	items.clear()
	for i in option.item_count:
		items.add_item(option.get_item_text(i))
		items.set_item_disabled(i, option.is_item_disabled(i))
	var index := maxi(option.selected, 0)
	if option.is_item_disabled(index):
		for i in option.item_count:
			if not option.is_item_disabled(i):
				index = i
				break
	if option.is_item_disabled(index): return
	editing = option
	picker.show()
	_place_list()
	items.grab_focus()
	items.select(index)
	items.ensure_current_is_visible()
	if editing == controls.get("drive"): _describe_mode(index)

func _place_list() -> void:
	if not editing: return
	var field := editing.get_global_rect()
	field.position -= picker.global_position
	var hint_top := info.global_position.y - picker.global_position.y
	var below := minf(picker.size.y,hint_top) - field.end.y - 6
	var above := field.position.y - 6
	var height := mini(400, 44 * items.item_count + 12)
	var up := below < height and above > below
	items.size = Vector2(minf(field.size.x,picker.size.x), minf(height, above if up else below))
	items.position = Vector2(clampf(field.position.x,0,picker.size.x-items.size.x),
		field.position.y-items.size.y-3 if up else field.end.y+3)
	items.ensure_current_is_visible()

func _finish_pick(confirm: bool) -> void:
	if not editing: return
	var option := editing
	var selected := items.get_selected_items()
	var index: int = -1 if selected.is_empty() else selected[0]
	editing = null
	pad_direction = Vector2i.ZERO
	picker.hide()
	option.grab_focus()
	if confirm and index >= 0 and not option.is_item_disabled(index) and index != option.selected:
		option.select(index)
		option.item_selected.emit(index)
	if option == controls.get("drive"): _describe("drive")

func _navigate(dir: Vector2i) -> void:
	if confirmation.visible:
		var current := choices.find(get_viewport().gui_get_focus_owner())
		choices[posmod(current + dir.x + dir.y,choices.size())].grab_focus()
		return
	if editing:
		var selected := items.get_selected_items()
		var next: int = -1 if selected.is_empty() else selected[0]
		for i in items.item_count:
			next = posmod(next + dir.x + dir.y, items.item_count)
			if not items.is_item_disabled(next):
				items.select(next)
				items.ensure_current_is_visible()
				if editing == controls.get("drive"): _describe_mode(next)
				break
		return
	var focus := get_viewport().gui_get_focus_owner()
	var index := pad_rows.find(focus)
	if index < 0:
		preset.grab_focus()
		return
	if dir.x and focus is OptionButton: return
	for i in pad_rows.size():
		index = posmod(index + dir.x + dir.y,pad_rows.size())
		var row := pad_rows[index] as BaseButton
		if row.is_visible_in_tree() and not row.disabled and row.focus_mode != FOCUS_NONE:
			row.grab_focus()
			if scroll.is_ancestor_of(row): scroll.ensure_control_visible(row)
			return

func _process(dt: float) -> void:
	if not visible or pad_direction == Vector2i.ZERO: return
	pad_delay -= dt
	if pad_delay <= 0.0:
		_navigate(pad_direction)
		pad_delay = 0.105

func _input(event: InputEvent) -> void:
	if visible and (event is InputEventJoypadMotion or event is InputEventJoypadButton):
		get_viewport().set_input_as_handled()
		if lab.pad >= 0 and event.device != lab.pad: return
		if event is InputEventJoypadMotion:
			if event.axis not in [JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y]: return
			var axis := Vector2i.RIGHT if event.axis == JOY_AXIS_LEFT_X else Vector2i.DOWN
			if absf(event.axis_value) < 0.36:
				if axis == pad_direction.abs(): pad_direction = Vector2i.ZERO
			elif absf(event.axis_value) > 0.65:
				var dir := axis * int(signf(event.axis_value))
				if dir != pad_direction:
					pad_direction = dir
					pad_delay = 0.38
					_navigate(dir)
			return
		if not event.pressed:
			held.erase(event.button_index)
			return
		if held.has(event.button_index): return
		held[event.button_index] = true
		pad_direction = Vector2i.ZERO
		if (editing or confirmation.visible) and event.button_index not in [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
			return
		match event.button_index:
			JOY_BUTTON_START, JOY_BUTTON_B: _request_exit()
			JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
				_step_section(-1 if event.button_index == JOY_BUTTON_LEFT_SHOULDER else 1)
			JOY_BUTTON_Y: _compare()
			JOY_BUTTON_DPAD_UP: _navigate(Vector2i.UP)
			JOY_BUTTON_DPAD_DOWN: _navigate(Vector2i.DOWN)
			JOY_BUTTON_DPAD_LEFT: _navigate(Vector2i.LEFT)
			JOY_BUTTON_DPAD_RIGHT: _navigate(Vector2i.RIGHT)
			JOY_BUTTON_A: _accept()
		return
	if not visible or not event is InputEventKey: return
	if editing or confirmation.visible or event.keycode in [KEY_ESCAPE,KEY_ENTER,KEY_KP_ENTER,KEY_SPACE,KEY_UP,KEY_DOWN]:
		get_viewport().set_input_as_handled()
		if not event.pressed: return
		pad_direction = Vector2i.ZERO
		match event.keycode:
			KEY_ESCAPE:
				if not event.echo: _request_exit()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if not event.echo: _accept()
			KEY_UP: _navigate(Vector2i.UP)
			KEY_DOWN: _navigate(Vector2i.DOWN)
			KEY_TAB: _navigate(Vector2i.UP if event.shift_pressed else Vector2i.DOWN)

func _accept() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if editing:
		_finish_pick(true)
	elif confirmation.visible:
		if choices.has(focus): focus.pressed.emit()
	elif focus is OptionButton:
		_begin_pick(focus)
	elif focus is BaseButton and pad_rows.has(focus) and not focus.disabled:
		if focus.toggle_mode: focus.button_pressed = not focus.button_pressed
		focus.pressed.emit()

func _cancel() -> void:
	_finish_pick(false)
	confirmation.hide()
	if comparing: _compare()
	state = before.duplicate()
	lab.road_water = previous_water
	lab.last_weather = state.weather
	lab.cycle_night = previous_cycle_night
	_apply()
	if state.night == 4:
		lab.get_node("Night").restore_cycle_phase(previous_phase)
	if lab.headlights != previous_lights:
		lab.lights()
	if lab.road_lights.high != previous_high:
		lab.toggle_high()
	hide()
	lab.pause_game(false)

func _config() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.set_value("lab","version",VERSION)
	cfg.set_value("lab","presentation_v2",true)
	for key in state: cfg.set_value("lab",key,state[key])
	return cfg

func _save() -> void:
	if comparing: _compare()
	var saved := _config().save(profile_path) == OK
	if not saved:
		_continue_editing()
		info.text = "Не удалось сохранить настройки. Повторите попытку."
		push_warning(info.text)
		return
	confirmation.hide()
	hide()
	lab.pause_game(false)
	var reload: bool = lab.vehicle_id != state.vehicle or before.get("passengers",0) != state.passengers or before.get("cargo",0) != state.cargo
	if reload:
		if lab.has_method("select_map"):
			get_tree().set_meta("resume_map",lab.map_index)
		get_tree().set_meta("resume_csv", csv.button_pressed)
		get_tree().call_deferred("reload_current_scene")
	elif csv.button_pressed != lab.telemetry.recording:
		lab.telemetry.toggle_recording()

