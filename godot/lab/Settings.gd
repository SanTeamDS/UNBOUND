extends Control

const Motion := preload("res://game/ui/shell/MenuMotion.gd")

signal closed(reload_required: bool)

const Breakout = preload("res://game/ui/shell/BreakoutStyle.gd")
const INK := Color("141310")
const PAPER := Color("fff0df")
const ORANGE := Color("ff4815")
var return_to_shell := false
var touch_id := -1
var touch_origin := Vector2.ZERO
var touch_scrolled := false
var touch_scroll_start := 0.0
var safe_rect := Rect2()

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
const RT_BALANCE := 9
const RT_QUALITY_PROFILE := 10
var mobile := OS.has_feature("mobile") or RenderingServer.get_current_rendering_method() == "mobile"
static func profile_for(is_mobile: bool) -> String:
	return "user://settings_mobile.cfg" if is_mobile else "user://settings_pc.cfg"

var profile_path: String:
	get: return profile_for(mobile)
var PATH: String:
	get:
		if not FileAccess.file_exists(profile_path) and FileAccess.file_exists(LEGACY_PATH):
			return LEGACY_PATH
		return profile_path
const NAMES := ["Телефон · Экономия","Телефон · Баланс","Телефон · Качество","ПК · Низкий","ПК · Средний","ПК · Высокий","ПК · Ультра","Пользовательский","ПК · Ультра+","RT · Баланс","RT · Качество"]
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
	[5,3,3,3,5,2,2,1,1,1,3,1],
	[5,3,1,3,2,2,2,0,1,0,3,1],
	[5,3,1,3,2,2,2,0,1,0,3,1]]
const ADVANCED := ["gi","ssil","probe","fog","auto_exposure","motion_blur","color_grade"]
const FORWARD_ONLY := ["ao","ssr","soft","filter","sharpness"] + ADVANCED
const RT_QUALITY := ["Быстродействие","Баланс","Качество"]
const RT_PARENT := {"rtao_quality":"rtao","rtgi_quality":"rtgi","rt_shadow_quality":"rt_shadows","rt_reflection_quality":"rt_wet_road"}
const ASSIST_KEYS := ["aid_abs","aid_tcs","aid_esc","aid_counter","aid_speed","aid_drift","aid_parking","aid_shift","aid_start","aid_split"]
const GROUPS := {
	"Экран":{
		"Частота кадров":["fps","vsync","stats"],
		"Камера":["fov"],
	},
	"Графика":{
		"Разрешение и сглаживание":["scale","adaptive","filter","sharpness","aa"],
		"Трассировка лучей":["rt_master","rt_shadows","rt_shadow_quality","rtao","rtao_quality","rtgi","rtgi_quality","rt_wet_road","rt_reflection_quality"],
		"Детализация мира":["lod","af","city_density","city_detail","surface_detail"],
		"Автомобили и зеркала":["finish","coat","dirt","mirrors"],
		"Освещение и отражения":["night","gi","ssil","ao","probe","ssr"],
		"Тени":["shadow","distance","split","soft","contact"],
		"Погода и эффекты":["weather","weather_cycle","wipers","weather_fx","fog","tracks"],
		"Постобработка":["exposure","auto_exposure","glow","color_grade","motion_blur"],
	},
	"Управление":{
		"Обзор и камера":["sens","pad_sens","touch_sens","motion"],
		"Сенсорные кнопки":["touch","left","size","opacity"],
		"Рулевое управление":["steering","steer","return"],
		"Геймпад":["deadzone","trigger_zone","bumpers"],
		"Телеметрия":["telemetry"],
	},
	"Помощники":{
		"Торможение и устойчивость":["aid_abs","aid_tcs","aid_esc"],
		"Руление и занос":["aid_counter","aid_speed","aid_drift","aid_parking"],
		"Трансмиссия и старт":["aid_shift","aid_start","aid_split"],
	},
	"Звук":{
		"Автомобиль":["engine_volume"],
		"Дорога и столкновения":["road_volume","effects_volume"],
	},
	"Автомобиль":{
		"Машина и загрузка":["physics_model","vehicle","passengers","cargo"],
		"Вождение и трансмиссия":["drive","manual","ackermann"],
	},
}
static var CATEGORIES := _category_keys()

static func _category_keys() -> Dictionary:
	var result := {}
	for section in GROUPS:
		result[section] = []
		for keys in GROUPS[section].values():
			result[section].append_array(keys)
	return result

const DETAILS := {
	"gi":"Отражённый свет окрашивает соседние поверхности.",
	"rtao":"Лучи проверяют, сколько света окружения перекрыто геометрией города, машин и персонажей. В Riverside заменяет SSAO.",
	"rtao_quality":"На выборку затенения используется 4, 8 или 16 лучей.",
	"rtgi":"В Riverside RTGI заменяет SDFGI. Лучи переносят рассеянный свет от поверхностей и витрин.",
	"rtgi_quality":"Число лучей на выборку непрямого света — 4, 6 или 8.",
	"rt_shadow_quality":"Меняет дальность RT-теней и число лучей для сглаживания краёв тени.",
	"rt_reflection_quality":"Дальность отражений на мокром асфальте — 32, 38,5 или 45 м.",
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
	"rt_shadows":"В Riverside трассируются тени солнца, луны, ближнего света и уличных фонарей. Под колёсами и ногами добавляются контактные тени.",
	"distance":"Дальние тени снижают плотность деталей вблизи.",
	"split":"Каскады повышают чёткость ближних теней.",
	"soft":"Смягчает тени вдали от объекта.",
	"ao":"Усиливает затенение под машиной и в углах. Работает и с RT.",
	"ssr":"Отражает объекты, которые видны на экране.",
	"rt_wet_road":"Мокрый асфальт отражает город, машины и персонажа. Пока работает RT, SSR отключены для всей сцены.",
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
	"Задайте частоту кадров и угол обзора.",
	"Настройте качество изображения, освещение, погоду и эффекты.",
	"Настройте руль, камеру, геймпад и кнопки.",
	"«По режиму» следует выбранному стилю вождения.",
	"Громкость каждой группы меняется независимо.",
	"Смена машины или загрузки перезапускает заезд.",
]
const OFF_ON := ["Выкл.","Вкл."]
const LEVELS := [0,10,20,30,40,50,60,70,80,90,100]
const LOOK_SPEED := [0.5,0.75,1.0,1.25,1.5,2.0]
# Every helper can follow the driving mode, be disabled, or use a selectable
# intervention strength.  The old first three values remain compatible with
# saved profiles and existing controller tests.
const AID := ["По режиму","Выкл.","Полностью","Мягко"]
const ROWS := {
	"city_density":["Плотность города",["Обычная","Высокая","Максимальная"]],
	"city_detail":["Детализация города",["Низкая","Средняя","Высокая"]],
	"gi":["Глобальное освещение SDFGI",OFF_ON],
	"rt_master":["Трассировка лучей",OFF_ON],
	"rtao":["Затенение с трассировкой (RTAO)",OFF_ON],
	"rtao_quality":["Качество RTAO",RT_QUALITY],
	"rtgi":["Глобальное освещение RTGI",OFF_ON],
	"rtgi_quality":["Качество RTGI",RT_QUALITY],
	"rt_shadow_quality":["Качество RT-теней",RT_QUALITY],
	"rt_reflection_quality":["Качество RT-отражений",RT_QUALITY],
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
	"weather_cycle":["Смена погоды в городе",["Выкл.","Авто"]],
	"wipers":["Дворники",["Авто","Выкл.","Медленно","Быстро"]],
	"weather_fx":["Эффекты погоды",["Минимум","Средние","Высокие"]],
	"fps":["Лимит FPS",[30,45,60,90,120,0]],
	"stats":["Счётчик FPS",OFF_ON],
	"scale":["Разрешение 3D",[50,70,85,100,125,150]],
	"adaptive":["Автонастройка",["Выкл.","Разрешение","Профиль и 3D"]],
	"aa":["Сглаживание",["Выкл.","FXAA","MSAA 2×","MSAA 4×","TAA"]],
	"shadow":["Карта теней",["Выкл.",1024,2048,4096]],
	"rt_shadows":["RT-тени",OFF_ON],
	"distance":["Дальность теней, м",[35,45,55,70,100,150]],
	"split":["Каскады",[1,2,4]],
	"ao":["Затенение (SSAO)",["Выкл.","Среднее","Высокое"]],
	"ssr":["Отражения SSR",OFF_ON],
	"rt_wet_road":["RT-отражения на мокрой дороге",OFF_ON],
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
	"sens":["Обзор мышью",LOOK_SPEED],
	"pad_sens":["Обзор правым стиком",LOOK_SPEED],
	"touch_sens":["Обзор касанием",LOOK_SPEED],
	"motion":["Динамика камеры",LEVELS],
	"engine_volume":["Двигатель и выхлоп",LEVELS],
	"road_volume":["Дорога и ветер",LEVELS],
	"effects_volume":["Скольжение и удары",LEVELS],
	"passengers":["Пассажиры · по 75 кг",[0,1,2,3]],
	"cargo":["Груз в багажнике, кг",[0,30,60,90,120,150,200,250,300]],
	"physics_model":["Физика автомобиля",["UNBOUND · основная","RC12 · альтернативная"]],
	"vehicle":["Автомобиль при продолжении",["Sport · RWD","Hatch · FWD","Offroad · AWD"]],
	"drive":["Режим вождения",MODES],
	"aid_abs":["ABS · антиблокировка",AID],
	"aid_tcs":["TCS · контроль тяги",AID],
	"aid_esc":["ESC · стабилизация",AID],
	"aid_counter":["Контрруление",AID],
	"aid_speed":["Адаптивный руль",AID],
	"aid_drift":["Помощь при заносе",AID],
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
var wait_vertical_release := false
const FootBindings := preload("res://game/ui/FootBindings.gd")
var bindings: FootBindings
var pad_info := Label.new()
var lab: Node
var stats := preload("res://lab/FrameStats.gd").new()
const DEFAULTS := {
	"city_density":1,"city_detail":2,
	"rt_master":0,"rtao":0,"rtao_quality":1,"rt_wet_road":0,"rt_shadows":0,"rtgi":0,
	"rtgi_quality":1,"rt_shadow_quality":1,"rt_reflection_quality":1,
	"gi":0,"ssil":0,"probe":0,"fog":0,"auto_exposure":0,"motion_blur":0,"color_grade":0,
	"finish":1,"surface_detail":1,"dirt":0,"af":2,
	"aid_abs":0,"aid_tcs":0,"aid_esc":0,"aid_counter":0,"aid_speed":0,"aid_drift":0,"aid_parking":0,"aid_shift":0,"aid_start":0,"aid_split":0,
	"wipers":0,"adaptive":0,"mirrors":1,
	"night":0,"weather":0,"weather_cycle":0,"weather_fx":1,
	"motion":10,"engine_volume":8,"road_volume":7,"effects_volume":8,
	"physics_model":0,"vehicle":0,"passengers":0,"cargo":0,"drive":0,"telemetry":0,"manual":0,"steering":0,"tracks":2,"stats":0,"filter":1,"sharpness":2,
	"vsync":1,"contact":1,"exposure":2,"fov":2,"sens":2,"pad_sens":2,"touch_sens":2,"touch":0,
	"left":0,"size":2,"opacity":2,"steer":1,"ackermann":4,"return":1,"deadzone":2,"trigger_zone":2,"bumpers":0
}
var state := DEFAULTS.duplicate()
var custom_assists: Dictionary = {}
var before: Dictionary
var previous_lights := false
var previous_water := 0.0
var previous_pool := 0.0
var previous_cycle_night := false
var previous_phase := 0.0
var previous_weather := []
var previous_high := false
var controls := {}
var rt_fold: Control
var rt_list: VBoxContainer
var rt_slide: Tween
var rt_expanded := false
var scroll: ScrollContainer
var load_info := Label.new()
var csv := CheckButton.new()
var preset := OptionButton.new()
var forward := RenderingServer.get_current_rendering_method()=="forward_plus"
var default_profile := 1 if mobile else 4
const Field := preload("SettingField.gd")
const Help := preload("SettingHelp.gd")
var mouse_field: Field
var touch_field: Field
const Print := preload("SettingsPrint.gd")
var spread := HBoxContainer.new()
var poster := Control.new()
var tabs := GridContainer.new()
var sheet := PanelContainer.new()
var heading := HBoxContainer.new()
var shortcuts_hint := Label.new()
var actions := HBoxContainer.new()
var tuning: Button
var backdrop := ColorRect.new()
var section_index := 0
var pages: Array[VBoxContainer] = []
var last_focus := {}
var info := Label.new()
var compare := Button.new()
var draft: Dictionary
var comparing := false
var preview := preload("CompareView.gd").new()
var preview_focus: Control
var stick_x := 0.0
var active_key := ""
var assist_heading := Label.new()
var replaced_realism := false
var assignments_panel: Control
var device_buttons: Array[Button] = []
var device_origin: Button

func setup(scene: Node) -> void:
	lab = scene
	if "controls" in scene and not OS.has_feature("mobile"): bindings = scene.controls.bindings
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

static func migration_keys(cfg: ConfigFile, is_mobile: bool) -> Array:
	var saved = cfg.get_value("lab", "preset", -1)
	if not (saved is int and saved >= 0 and saved < PROFILES.size() and saved != CUSTOM) or (saved < 3) == is_mobile:
		return []
	var keys := ["stats","night","weather","wipers","fov"]
	for section in ["Управление","Помощники","Звук","Автомобиль"]:
		if CATEGORIES.has(section):
			keys.append_array(CATEGORIES[section])
	return keys

func _restore(cfg: ConfigFile, legacy := false) -> void:
	var version = cfg.get_value("lab","version",0)
	if version not in [1,VERSION]:
		return
	if bindings: bindings.restore(cfg)
	replaced_realism = version == 1 and cfg.get_value("lab","drive",-1) == 3
	var saved = cfg.get_value("lab","preset",-1)
	var standard: bool = saved is int and saved >= 0 and saved < PROFILES.size() and saved != CUSTOM
	var retained := migration_keys(cfg, mobile) if legacy else []
	var migrate := not retained.is_empty()
	var keys := state.keys()
	if migrate:
		_reset_state()
		keys = retained
	for key in keys:
		var fallback = cfg.get_value("lab","sens",state[key]) if key in ["pad_sens","touch_sens"] else state[key]
		var value = cfg.get_value("lab",key,fallback)
		var limit: int = NAMES.size()-1 if key=="preset" else ROWS[key][1].size()-1
		if value is int and value>=0 and value<=limit:
			state[key] = value
	for key in ASSIST_KEYS:
		var saved_custom = cfg.get_value("lab", "custom_" + key, state[key] if state.preset == CUSTOM else DEFAULTS[key])
		custom_assists[key] = int(saved_custom)
	if not cfg.has_section_key("lab","rt_master"):
		state.rt_master = int(bool(state.rt_shadows or state.rtgi or state.rt_wet_road or state.rtao))
	if standard and not migrate:
		# Presets used to inherit forced V-Sync. Preserve custom choices.
		if not mobile and not cfg.has_section_key("lab","presentation_v2"):
			state.vsync = 0
		var limit: int = state.fps
		_profile(saved)
		if state.adaptive == 2 and cfg.has_section_key("lab","fps"):
			state.fps = limit

func _rt_available() -> bool:
	return forward and not mobile and is_instance_valid(lab) and "presentation" in lab and lab.presentation.supports_city_rt()

func _profile(index: int) -> void:
	if index < 0 or index >= PROFILES.size():
		return
	if index == CUSTOM:
		state.preset = CUSTOM
		for key in ASSIST_KEYS: state[key] = int(custom_assists.get(key, DEFAULTS[key]))
		return
	if index >= RT_BALANCE:
		if not _rt_available():
			_profile(default_profile)
			return
		# Inherit the high profile's geometry and material settings.
		_profile(5)
		state.preset = index
		state.rt_master = 1
		state.rt_shadows = 1
		state.rt_wet_road = 1
		state.rtgi = int(index == RT_QUALITY_PROFILE)
		state.probe = 1
		state.fog = 1
		state.filter = 0
		for key in RT_PARENT: state[key] = 1 + state.rtgi
		for i in PROFILES[index].size():
			state[PROFILE_KEYS[i]] = PROFILES[index][i]
		for key in ASSIST_KEYS: state[key] = DEFAULTS[key]
		return
	if index == ULTRA_PLUS and not forward:
		index = default_profile
	state.preset = index
	state.rt_master = 0
	state.rt_wet_road = 0
	state.rt_shadows = 0
	state.rtao = 0
	state.rtgi = 0
	for key in RT_PARENT: state[key] = DEFAULTS[key]
	for key in ADVANCED:
		# Auto exposure remains an explicit post-process option. Do not enable it
		# from a quality preset because it changes scene luminance between bright
		# lamps and dark vehicle interiors.
		state[key] = int(index == ULTRA_PLUS and key not in ["motion_blur", "auto_exposure"])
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
	for key in ASSIST_KEYS: state[key] = DEFAULTS[key]

func choose_profile(index: int) -> void:
	if index == CUSTOM:
		_profile(CUSTOM)
		_apply()
		return
	if index >= 0 and index < PROFILES.size() and state.adaptive == 2 and state.preset != index:
		var limit: int = state.fps
		_profile(index)
		state.fps = limit
		_apply()

func _box(fill: Color, margin := 0, tilt := 0.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.skew = Vector2(tilt,0)
	style.set_content_margin_all(margin)
	return style

func _paper_panel() -> StyleBoxFlat:
	var paper := _box(PAPER, 20)
	paper.border_width_top = 5
	paper.border_color = ORANGE
	paper.shadow_color = Color(INK, 0.48)
	paper.shadow_offset = Vector2(7,7)
	paper.shadow_size = 3
	return paper

func _style_menu() -> void:
	theme = Theme.new()
	theme.default_font = Breakout.font(false)
	theme.default_font_size = 17
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	theme.set_color("font_color", "Label", INK)
	theme.set_constant("separation","HBoxContainer",10)
	var normal := _box(INK, 8)
	var hover := _box(Color("ff9767"), 8)
	var active := _box(ORANGE, 8)
	var disabled := _box(Color("e5d6c6"), 8)
	var focus := _box(ORANGE, 0)
	focus.border_color = INK
	focus.set_border_width_all(2)
	for type in ["Button","OptionButton","CheckButton"]:
		theme.set_stylebox("normal",type,normal)
		theme.set_stylebox("hover",type,hover)
		theme.set_stylebox("pressed",type,active)
		theme.set_stylebox("hover_pressed",type,active)
		theme.set_stylebox("disabled",type,disabled)
		theme.set_stylebox("focus",type,focus)
		theme.set_color("font_color",type,PAPER)
		theme.set_color("font_hover_color",type,INK)
		theme.set_color("font_focus_color",type,INK)
		theme.set_color("font_pressed_color",type,INK)
		theme.set_color("font_hover_pressed_color",type,INK)
		theme.set_color("font_disabled_color",type,Color("66594c"))
	theme.set_stylebox("scroll","VScrollBar",_box(Color("eadac8"),4))
	theme.set_stylebox("grabber","VScrollBar",_box(ORANGE,4))
	for slot in ["grabber_highlight","grabber_pressed"]:
		theme.set_stylebox(slot,"VScrollBar",_box(ORANGE,5))

func _layout_panel() -> void:
	safe_rect = Rect2(Vector2.ZERO,size)
	if OS.has_feature("mobile"):
		var safe := get_screen_transform().affine_inverse() * Rect2(DisplayServer.get_display_safe_area())
		if safe_rect.intersects(safe):
			safe_rect = safe_rect.intersection(safe)
	var side := roundf(maxf(30, (safe_rect.size.x-1540)*.5))
	sheet.position = safe_rect.position.ceil()+Vector2(side,14)
	sheet.size = safe_rect.size.floor()-Vector2(side*2,28)
	tabs.columns = CATEGORIES.size() if sheet.size.x>=900 else 3
	preview.layout(safe_rect)
	poster.visible = sheet.size.x >= 1140
	poster.custom_minimum_size.x = roundf(minf(440,sheet.size.x*.29))
	if editing: _place_list()

func _build() -> void:
	_style_menu()
	backdrop.color = PAPER
	backdrop.draw.connect(Print.grain.bind(backdrop))
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(sheet)
	resized.connect(_layout_panel)
	_layout_panel()
	sheet.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
	var stack := VBoxContainer.new()
	sheet.add_child(stack)
	stack.add_theme_constant_override("separation",9)
	stack.add_child(heading)
	var title := Label.new()
	title.text = "НАСТРОЙКИ"
	title.add_theme_font_override("font", Breakout.font(true))
	title.add_theme_font_size_override("font_size",42)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.add_child(Print.brand())
	heading.add_child(title)
	var profile := Label.new()
	profile.text = "Профиль графики"
	heading.add_child(profile)
	if lab.has_method("open_tuning") and lab.car.has_method("set_command"):
		tuning = Button.new()
		tuning.text = "Физика" if OS.has_feature("mobile") else "Физика   F6"
		tuning.custom_minimum_size = Vector2(116,46)
		tuning.pressed.connect(lab.open_tuning)
		heading.add_child(tuning)
	stack.add_child(tabs)
	tabs.add_theme_constant_override("h_separation",3)
	tabs.add_theme_constant_override("v_separation",3)
	for section in CATEGORIES:
		var tab := Button.new()
		tab.text = section
		tab.toggle_mode = true
		tab.focus_mode = FOCUS_ALL
		var focus_line := StyleBoxFlat.new()
		focus_line.draw_center = false
		focus_line.border_width_top = 4
		focus_line.border_color = ORANGE
		tab.add_theme_stylebox_override("focus",focus_line)
		tab.custom_minimum_size.y = 48
		tab.size_flags_horizontal = SIZE_EXPAND_FILL
		Print.tab_style(tab)
		Motion.new().attach(tab)
		tab.pressed.connect(_section.bind(tabs.get_child_count()))
		tabs.add_child(tab)
	preset.custom_minimum_size.x = 275
	preset.focus_entered.connect(_describe.bind("preset"))
	preset.mouse_entered.connect(_describe.bind("preset"))
	heading.add_child(preset)
	heading.add_child(compare)
	if tuning:
		heading.move_child(tuning,-1)
		Print.outline(tuning)
	Print.outline(compare)
	profile.add_theme_font_size_override("font_size",15)
	compare.text = "Показать до"
	compare.custom_minimum_size.x = 154
	compare.pressed.connect(_compare)
	preset.custom_minimum_size.y = 46
	for i in NAMES.size():
		if i >= RT_BALANCE and not _rt_available(): break
		preset.add_item(NAMES[i])
	preset.set_item_disabled(CUSTOM,false)
	preset.set_item_disabled(ULTRA_PLUS,not forward)
	if mobile:
		for i in range(3,7): preset.set_item_disabled(i,true)
	preset.item_selected.connect(func(i: int): _profile(i); _apply(); _describe("preset"))
	scroll = ScrollContainer.new()
	scroll.follow_focus = true
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var inset := StyleBoxEmpty.new()
	inset.set_content_margin_all(4)
	scroll.add_theme_stylebox_override("panel",inset)
	spread.size_flags_vertical = SIZE_EXPAND_FILL
	spread.add_theme_constant_override("separation",18)
	stack.add_child(spread)
	scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	spread.add_child(scroll)
	spread.add_child(poster)
	poster.mouse_filter = MOUSE_FILTER_IGNORE
	poster.draw.connect(Print.plate.bind(poster))
	var body := VBoxContainer.new()
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(body)
	for section in CATEGORIES:
		var list := VBoxContainer.new()
		pages.append(list)
		body.add_child(list)
		if section == "Управление":
			list.add_child(Print.group_title("Назначения устройств"))
			var devices := HBoxContainer.new()
			list.add_child(devices)
			for label in ["Клавиатура","Мышь","Геймпад","Сенсорный экран"]:
				var button := Button.new()
				button.text = label
				button.size_flags_horizontal = SIZE_EXPAND_FILL
				button.custom_minimum_size.y = 52
				button.pressed.connect(_open_device.bind(button,device_buttons.size()))
				button.focus_entered.connect(_action_help.bind("Назначения устройств сохраняются сразу, отдельно от остальных настроек."))
				devices.add_child(button)
				device_buttons.append(button)
		for group_name in GROUPS[section]:
			var start := list.get_child_count()
			var keys: Array = GROUPS[section][group_name]
			if keys[0]=="rt_master":
				if not _rt_available(): continue
				_build_rows(list,["rt_master"])
				rt_fold = Control.new()
				rt_fold.clip_contents = true
				rt_fold.mouse_filter = MOUSE_FILTER_IGNORE
				list.add_child(rt_fold)
				rt_list = VBoxContainer.new()
				rt_list.add_theme_constant_override("separation",2)
				rt_fold.add_child(rt_list)
				rt_list.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
				_build_rows(rt_list,keys.slice(1))
				rt_list.minimum_size_changed.connect(_resize_rt)
				rt_fold.hide()
			else:
				_build_rows(list,keys)
			if list.get_child_count() == start: continue
			var header := Print.group_title(group_name)
			list.add_child(header)
			list.move_child(header,start)
		if section=="Управление" and bindings:
			list.add_child(Print.group_title("Клавиатура  /  Пешком"))
			bindings.build(list,info)
	info.custom_minimum_size.y = 72
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_font_size_override("font_size", 17)
	var note := _box(INK,10)
	note.content_margin_left = 66
	note.content_margin_right = 20
	info.add_theme_color_override("font_color",PAPER)
	info.draw.connect(Print.help_icon.bind(info))
	info.add_theme_stylebox_override("normal",note)
	info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stack.add_child(info)
	_build_actions(stack)
	assignments_panel = preload("res://game/ui/ControlSettingsPanel.gd").new()
	add_child(assignments_panel)
	assignments_panel.closed.connect(_close_device)
	assignments_panel.hide()
	add_child(preview)
	preview.show_before.connect(_preview_graphics)
	preview.closed.connect(_compare)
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
	var background := _box(INK,6)
	background.set_border_width_all(2)
	background.border_color = ORANGE
	items.add_theme_stylebox_override("panel",background)
	items.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
	var highlight := _box(ORANGE)
	for slot in ["selected","selected_focus","hovered_selected","hovered_selected_focus"]:
		items.add_theme_stylebox_override(slot,highlight)
	items.add_theme_color_override("font_color",PAPER)
	items.add_theme_color_override("font_selected_color",INK)
	items.add_theme_color_override("font_hovered_selected_color",INK)
	items.mouse_force_pass_scroll_events = false
	items.gui_input.connect(_hover_item)
	items.add_theme_constant_override("v_separation",16)
	items.add_theme_font_size_override("font_size",20)
	items.item_clicked.connect(func(index: int, _pos: Vector2, button: int):
		if button == MOUSE_BUTTON_LEFT and not items.is_item_disabled(index):
			items.select(index)
			_finish_pick(true))
	for row in pad_rows:
		if row == preset:
			row.gui_input.connect(_field_input.bind(row))
	_build_confirmation()
	_section(CATEGORIES.size() - 1)

func _open_device(button: Button, index: int) -> void:
	device_origin = button
	pad_direction = Vector2i.ZERO
	held.clear()
	sheet.hide()
	assignments_panel.open(index)

func _close_device() -> void:
	sheet.show()
	device_origin.grab_focus()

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
			_describe_choice(index)

func _build_confirmation() -> void:
	add_child(confirmation)
	confirmation.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	confirmation.color = Color(INK,0.76)
	confirmation.hide()
	var center := CenterContainer.new()
	confirmation.add_child(center)
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel",_paper_panel())
	center.add_child(panel)
	var stack := VBoxContainer.new()
	panel.add_child(stack)
	stack.add_theme_constant_override("separation",18)
	var banner := Control.new()
	banner.custom_minimum_size.y = 20
	banner.draw.connect(Print.stripes.bind(banner))
	stack.add_child(banner)
	var title := Label.new()
	title.text = "СОХРАНИТЬ НАСТРОЙКИ?"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", Breakout.font(true))
	title.add_theme_font_size_override("font_size",32)
	stack.add_child(title)
	var actions := HBoxContainer.new()
	stack.add_child(actions)
	for action in [["Нет",_cancel],["Да",_save]]:
		var button := Button.new()
		button.text = action[0]
		button.custom_minimum_size = Vector2(208,56)
		if choices.is_empty(): Print.outline(button)
		button.add_theme_font_override("font", Breakout.font(true))
		button.add_theme_font_size_override("font_size",23)
		button.pressed.connect(action[1])
		actions.add_child(button)
		Motion.new().attach(button)
		choices.append(button)

func _request_exit() -> void:
	mouse_field = null
	touch_field = null
	touch_id = -1
	pad_direction = Vector2i.ZERO
	if editing:
		_finish_pick(false)
	elif confirmation.visible:
		_continue_editing()
	elif comparing:
		_compare()
	elif state == before and csv.button_pressed == lab.telemetry.recording and (not bindings or bindings.keys==bindings.saved):
		_cancel()
	else:
		return_focus = get_viewport().gui_get_focus_owner()
		confirmation.show()
		Motion.fade(confirmation,0.17,0.15)
		Motion.cascade(choices[0].get_parent())
		choices.back().grab_focus()

func _continue_editing() -> void:
	confirmation.hide()
	pad_direction = Vector2i.ZERO
	if return_focus and return_focus.is_visible_in_tree():
		return_focus.grab_focus()
	else:
		preset.grab_focus()

func _value_caption(key: String, value: Variant) -> String:
	if key == "fps" and value == 0: return "Без лимита"
	if key in ["opacity","size","deadzone","trigger_zone"]:
		return str(roundi(value*100))+"%"
	if key in ["scale","motion","ackermann"] or key.ends_with("_volume"):
		return str(value)+"%"
	if key.ends_with("sens"): return str(value).replace(".",",")+"×"
	return str(value)

func _resize_rt() -> void:
	if rt_expanded and (not rt_slide or not rt_slide.is_valid()):
		rt_fold.custom_minimum_size.y = rt_list.get_combined_minimum_size().y

func _rt_frame(amount: float) -> void:
	rt_fold.custom_minimum_size.y = roundf(rt_list.get_combined_minimum_size().y*amount)
	rt_list.modulate.a = amount
	rt_fold.visible = amount>0

func _sync_rt() -> void:
	if not rt_fold: return
	var enabled := bool(state.rt_master)
	if controls.has("ao"): controls.ao.disabled = enabled and state.rtao and lab.in_city
	for key in RT_PARENT:
		var parent: String = RT_PARENT[key]
		controls[parent].disabled = not enabled
		controls[key].disabled = not enabled or not state[parent]
	if enabled == rt_expanded: return
	rt_expanded = enabled
	if rt_slide and rt_slide.is_valid(): rt_slide.kill()
	var focus := get_viewport().gui_get_focus_owner()
	if not enabled and focus and rt_fold.is_ancestor_of(focus):
		controls.rt_master.grab_focus()
	var target := float(enabled)
	if not controls.rt_master.is_visible_in_tree() or comparing:
		_rt_frame(target)
		return
	var start := rt_list.modulate.a if rt_fold.visible else 0.0
	if enabled: rt_fold.show()
	rt_slide = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rt_slide.tween_method(_rt_frame,start,target,0.25 if enabled else 0.18)
	if enabled and controls.rt_master.has_focus():
		var top: float = controls.rt_master.get_parent().position.y - 40
		if top > scroll.scroll_vertical:
			rt_slide.parallel().tween_property(scroll,"scroll_vertical",int(top),0.23)

func _build_rows(list: VBoxContainer, order: Array) -> void:
	for key in order:
		if key == "weather_cycle" and not lab.has_method("_advance_weather_cycle"): continue
		if key == "sens" and OS.has_feature("mobile"): continue
		if not forward and key in FORWARD_ONLY: continue
		if key in RT_PARENT and not controls.has(RT_PARENT[key]): continue
		if not lab.driver and key in ["drive","deadzone","trigger_zone","bumpers"]: continue
		if key == "aid_abs":
			assist_heading.custom_minimum_size.y = 42
			assist_heading.add_theme_font_override("font",Breakout.font(true))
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
			pad_info.add_theme_font_override("font",Breakout.font(true))
			pad_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			list.add_child(pad_info)
			_pad_status()
			Input.joy_connection_changed.connect(_pad_status.unbind(2), CONNECT_DEFERRED)
			var hint := Label.new()
			hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			hint.text = "Левый стик — руль, правый — обзор. RT / LT — газ и тормоз. После остановки отпустите LT и нажмите снова для заднего хода.
A — ручник, B — сброс удержанием, X — режим, Y — камера.
Крестовина ↑ фары, ↓ аварийка, ← → поворотники. L3 — дворники, R3 — дальний. Start — пауза и продолжение."
			list.add_child(hint)
			hint.text += "
В ручном режиме LB / RB — передачи вниз / вверх. Если на них педали, переключайте крестовиной ← / →. В ручном режиме для заднего хода выберите R через N и нажмите газ."
		var row := HBoxContainer.new()
		list.add_child(row)
		var label := Label.new()
		label.text = ROWS[key][0]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(label)
		var option := Field.new()
		option.configure(label, ROWS[key][1] == OFF_ON)
		if list==rt_list: option.custom_minimum_size.y = 52
		row.add_child(option)
		for v in ROWS[key][1]:
			option.add_item(_value_caption(key,v))
			if key=="scale" and v>100 and mobile:
				option.set_item_disabled(option.item_count-1,true)
		if key=="aa" and not forward: option.set_item_disabled(4,true)
		var space := _box(Color.TRANSPARENT,6)
		space.content_margin_left = 60 if key in RT_PARENT else (36 if list==rt_list else 21)
		if key in RT_PARENT:
			space.border_width_left = 2
			space.border_color = ORANGE
			space.expand_margin_left = -36
		label.add_theme_stylebox_override("normal",space)
		label.mouse_filter = MOUSE_FILTER_PASS
		option.focus_entered.connect(_describe.bind(key))
		option.mouse_entered.connect(_describe.bind(key))
		label.mouse_entered.connect(_describe.bind(key))
		option.item_selected.connect(_change.bind(key))
		option.item_selected.connect(_describe.bind(key).unbind(1))
		controls[key] = option
		if key == "cargo":
			load_info.add_theme_font_size_override("font_size",15)
			load_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			list.add_child(load_info)
		if key == "telemetry":
			csv.text = "Запись CSV  ·  F4  ·  до 5 минут"
			csv.custom_minimum_size.y = 48
			list.add_child(csv)

func _build_actions(stack: VBoxContainer) -> void:
	stack.add_child(actions)
	shortcuts_hint.size_flags_horizontal = SIZE_EXPAND_FILL
	shortcuts_hint.add_theme_font_size_override("font_size",15)
	actions.add_child(shortcuts_hint)
	for action in [["Сбросить",_defaults],["Готово",_request_exit]]:
		var button := Button.new()
		actions.add_child(button)
		button.text = action[0]
		button.custom_minimum_size = Vector2(188,50)
		button.add_theme_font_override("font",Breakout.font(true))
		button.add_theme_font_size_override("font_size",20)
		button.pressed.connect(action[1])
		var explanation := "Вернуть стандартные настройки всех разделов и клавиш. Изменения можно отменить при выходе." if action[0]=="Сбросить" else "Закрыть настройки. Если вы меняли параметры, игра предложит сохранить их."
		button.focus_entered.connect(_action_help.bind(explanation))
		button.mouse_entered.connect(_action_help.bind(explanation))
		if button.text=="Сбросить": Print.outline(button)
		if button.text=="Готово":
			button.add_theme_stylebox_override("normal",_box(ORANGE,8))
			button.add_theme_color_override("font_color",INK)

	_shortcuts("touch" if OS.has_feature("mobile") else "keyboard")
	# Keep controller traversal in layout order even when rows are offscreen.
	pad_rows = stack.find_children("*","BaseButton",true,false)
	for button in pad_rows:
		if not button is Field and button.get_parent() != tabs:
			Motion.new().attach(button)
	for tab in tabs.get_children(): pad_rows.erase(tab)
	if tuning:
		pad_rows.erase(tuning)
		pad_rows.push_front(tuning)
	pad_rows.erase(compare)
	pad_rows.append(compare)

func _action_help(message: String) -> void:
	if not confirmation.visible and not editing:
		active_key = ""
		info.text = message

func _shortcuts(device: String) -> void:
	if preview.device!=device or preview.flip.text.is_empty(): preview.labels(device)
	compare.text = "Сравнить" + ("   Y" if device=="gamepad" else ("   F5" if device=="keyboard" else ""))
	if tuning:
		tuning.text = "Физика" + ("   X" if device=="gamepad" else ("   F6" if device=="keyboard" else ""))
	actions.get_child(1).text = "Сбросить" + ("   L3" if device=="gamepad" else ("   F1" if device=="keyboard" else ""))
	actions.get_child(2).text = "Готово" + ("   Start" if device=="gamepad" else ("   F10" if device=="keyboard" else ""))
	match device:
		"keyboard": shortcuts_hint.text = "PgUp / PgDn   Разделы       ← →   Значение       Esc   Назад"
		"gamepad": shortcuts_hint.text = "LB / RB   Разделы       ← →   Значение       B   Назад"
		"touch": shortcuts_hint.text = "Нажмите вкладку сверху. Листайте список пальцем."

func _step_section(step: int) -> void:
	if comparing: return
	_section(posmod(section_index + step, pages.size()))

func _section(index: int) -> void:
	mouse_field = null
	touch_field = null
	touch_id = -1
	var focus := get_viewport().gui_get_focus_owner()
	if focus and scroll.is_ancestor_of(focus):
		last_focus[section_index] = focus
	section_index = index
	for tab in tabs.get_children():
		tab.set_pressed_no_signal(tab.get_index() == index)
	for i in pages.size():
		pages[i].visible = i == index
	scroll.scroll_vertical = 0
	if is_visible_in_tree() and not comparing:
		Motion.cascade(pages[index])
		tabs.get_child(index).get_node("Motion").highlight()
	_describe("")
	if not is_visible_in_tree() or comparing: return
	var remembered: BaseButton = last_focus.get(index)
	if remembered and remembered.is_visible_in_tree() and not remembered.disabled:
		remembered.grab_focus()
		scroll.ensure_control_visible.call_deferred(remembered)
		if remembered is Field: _describe(controls.find_key(remembered))
		return
	if pages[index].is_ancestor_of(device_buttons[0]):
		device_buttons[0].grab_focus()
		return
	for key in CATEGORIES.values()[index]:
		if controls.has(key) and not controls[key].disabled:
			controls[key].grab_focus()
			_describe(key)
			return

func _describe_choice(index: int) -> void:
	if editing and index>=0:
		_describe("preset" if editing==preset else controls.find_key(editing),items.get_item_metadata(index))

func _describe(key: String, choice := -1) -> void:
	if confirmation.visible: return
	if editing and choice<0: return
	if active_key != key and is_visible_in_tree() and info.visible:
		Motion.fade(info,0.14,0.76)
	active_key = key
	if comparing:
		info.text = "До изменений"
		return
	var value: int = state.get(key,0) if choice<0 else choice
	if key == "drive":
		_describe_mode(value)
		return
	if key == "":
		info.text = CATEGORY_HINTS[section_index]
		return
	if key=="rt_master":
		info.text = "Выберите, какие эффекты рассчитывать лучами. Чем больше эффектов включено, тем выше нагрузка на GPU." if value else "Трассировка отключена. Включите, чтобы настроить тени, затенение, освещение и отражения. При отключении выбор сохранится."
	elif key=="ao" and controls.ao.disabled:
		info.text = "Сейчас работает RTAO. При его отключении вернётся выбранный уровень SSAO."
	elif key=="filter":
		info.text = Help.scaling(value,get_viewport().scaling_3d_scale)
	elif key in RT_PARENT:
		info.text = DETAILS[key]
		if controls[key].disabled:
			info.text += " Сначала включите «%s»." % ROWS[RT_PARENT[key]][0]
		else:
			info.text += " " + ["Минимальная нагрузка для этого эффекта.","Средняя нагрузка на GPU.","Максимальная нагрузка для этого эффекта."][value]
	elif key in ["split","distance","soft"] and controls[key].disabled:
		info.text = "Параметр не влияет на нагрузку, пока не используются обычные карты теней."
	elif key=="aa" and controls.aa.disabled:
		info.text = "FSR 2 сглаживает изображение. Предыдущий режим вернётся при его отключении."
	elif key=="sharpness" and controls.sharpness.disabled:
		info.text = "Для настройки резкости выберите FSR 1 ниже 100% или FSR 2 до 100%."
	else:
		info.text = Help.describe(key,value,DETAILS.get(key,""))

func _compare() -> void:
	mouse_field = null
	touch_field = null
	touch_id = -1
	pad_direction = Vector2i.ZERO
	stick_x = 0
	if not comparing:
		draft = state.duplicate()
		preview_focus = get_viewport().gui_get_focus_owner()
		comparing = true
		backdrop.hide()
		sheet.hide()
		preview.open()
	else:
		preview.close()
		comparing = false
		_preview_graphics(false)
		backdrop.show()
		sheet.show()
		Motion.fade(sheet)
		if preview_focus and preview_focus.is_visible_in_tree(): preview_focus.grab_focus()
		else: compare.grab_focus()
		_describe(active_key)

func _preview_graphics(original: bool) -> void:
	state = draft.duplicate()
	if original:
		# Compare the rendered scene without reverting controls, sound or payload.
		for page in ["Экран","Графика"]:
			for key in CATEGORIES[page]:
				state[key] = before[key]
		state.preset = before.preset
	_apply()

func _pad_status() -> void:
	wait_vertical_release = false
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
	if state.preset != CUSTOM:
		for aid in ASSIST_KEYS: custom_assists[aid] = state[aid]
		state.preset = CUSTOM
	for key in ASSIST_KEYS:
		state[key] = index
		custom_assists[key] = index
		controls[key].select(index)
	_sync_assists()

func modified() -> bool:
	for key in ASSIST_KEYS:
		if state[key] != 0: return true
	return false

func mode_title(mode: int) -> String:
	return MODES[mode] + (" *" if modified() else "")

func _assist_summary(mode: int) -> String:
	var defaults := Vehicle.assist_defaults(mode)
	var enabled := PackedStringArray()
	var keys: Array = ASSIST_KEYS
	for i in keys.size():
		var key: String = keys[i]
		var choice: int = state[key]
		if (defaults[key.trim_prefix("aid_")] if choice == 0 else choice >= 2):
			enabled.append(AID_NAMES[i] + ("½" if choice == 3 else ""))
	return "Включены: " + ", ".join(enabled) if enabled.size() else "Все помощники выключены"

func _describe_mode(mode: int) -> void:
	info.text = MODE_HINTS[mode] + " Без заметной нагрузки.\n" + _assist_summary(mode)

func _show_migration() -> void:
	var notice := Label.new()
	notice.name = "ModeMigration"
	notice.text = "«Реализм» заменён на Normal. Ручные настройки сохранены.
" + _assist_summary(3)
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
	for key in ASSIST_KEYS:
		var status: String = OFF_ON[int(defaults[key.trim_prefix("aid_")])]
		if controls.has(key):
			controls[key].set_item_text(0,"По режиму · " + status)
	assist_heading.text = MODES[state.drive] + ("  *  Помощники изменены" if modified() else "  ·  По режиму")
	if controls.has("drive"):
		for i in MODES.size():
			controls.drive.set_item_text(i,mode_title(i))
	lab.hud.mode_button.text = mode_title(state.drive)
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
	if index==1 and key in RT_PARENT.values(): state.rt_master = 1
	if key=="rt_master" and index==1 and not (state.rt_shadows or state.rtgi or state.rt_wet_road or state.rtao):
		state.rt_shadows = 1
	if key == "aa" and controls.aa.disabled: return
	if index == 1 and key == "gi" and state.rt_master: state.rtgi = 0
	if index == 1 and key == "rt_master" and state.rtgi: state.gi = 0
	if index == 1 and key == "rtgi": state.gi = 0
	if key.begins_with("aid_") and state.preset != CUSTOM:
		for aid in ASSIST_KEYS: custom_assists[aid] = state[aid]
		state.preset = CUSTOM
	state[key] = index
	if key in ["sens","pad_sens","touch_sens"]:
		controls[key].select(index)
		_apply_look()
		return
	if key.begins_with("aid_"):
		custom_assists[key] = index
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
	if key == "physics_model":
		controls[key].select(index)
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
	if key in ["night","weather","weather_cycle","wipers"]:
		if key == "weather" and controls.has("weather_cycle"):
			state.weather_cycle = 0
			controls.weather_cycle.select(0)
		controls[key].select(index)
		lab.apply_weather()
		return
	if key.ends_with("_volume") or key == "motion":
		controls[key].select(index)
		_apply_feedback()
		if key == "road_volume":
			lab.apply_weather()
		return
	if key not in ["adaptive","drive","steering","tracks","stats","fov","touch","left","size","opacity","steer","return","deadzone","trigger_zone","bumpers"]:
		state.preset = CUSTOM
	_apply()

func _reset_state() -> void:
	state = DEFAULTS.duplicate()
	custom_assists.clear()
	for key in ASSIST_KEYS: custom_assists[key] = DEFAULTS[key]
	state.vsync = int(mobile)
	_profile(default_profile)

func _defaults() -> void:
	if bindings:
		bindings.keys = bindings.DEFAULTS.duplicate()
		bindings.refresh()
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
	if controls.has("filter"):
		controls.filter.disabled = scale_3d > 1.0 and state.adaptive == 0
		controls.sharpness.disabled = not (spatial or temporal)
	controls.aa.disabled = temporal
	# Retain the requested AA so adaptive scaling can cross native resolution.
	var aa: int = 0 if temporal else state.aa
	controls.aa.select(aa)
	preload("res://lab/LightingQuality.gd").apply_sampling(vp,scale_3d,temporal,spatial,
			forward and aa==4,[0,0,1,2,0][aa],aa==1,[2.0,1.0,0.5,0.0][state.sharpness],
			forward and state.af == 4 and state.lod == 3 and aa == 3)
	_describe(active_key)

func _apply_look() -> void:
	lab.sensitivity = _value("sens")
	lab.pad_sensitivity = _value("pad_sens")
	lab.touch_sensitivity = _value("touch_sens")

func _apply() -> void:
	_load_options()
	_apply_feedback()
	if "controls" in lab:
		lab.controls.configure_touch(_value("size"),_value("opacity"),bool(state.left))
	stats.visible = bool(state.stats)
	if not forward:
		if state.aa==4: state.aa=3
		for k in FORWARD_ONLY: state[k]=0
	if mobile: state.scale = mini(state.scale, 3)
	preset.select(state.preset)
	for key in controls:
		controls[key].select(state[key])
	_sync_rt()
	var traced: bool = controls.has("rt_shadows") and state.rt_master and state.rt_shadows and lab.in_city
	controls.distance.disabled = state.shadow == 0 and not traced
	controls.split.disabled = traced or state.shadow == 0
	if controls.has("soft"): controls.soft.disabled = traced or state.shadow == 0
	Engine.max_fps = _value("fps")
	if DisplayServer.get_name()!="headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if state.vsync else DisplayServer.VSYNC_DISABLED)
	var scale_3d: float = _value("scale")*0.01
	apply_scale(scale_3d)
	get_viewport().mesh_lod_threshold = [4.0,2.0,1.0,0.5][state.lod]
	var sun: DirectionalLight3D = lab.get_node("Sun")
	sun.shadow_enabled = state.shadow>0
	preload("res://lab/LightingQuality.gd").configure_local_shadows(get_viewport(),forward,_value("shadow") if state.shadow else 0)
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
	_apply_look()
	lab.apply_mode(state.drive)
	if lab.car.has_method("set_assists"):
		lab.car.ackermann = _value("ackermann") * 0.01
	_sync_assists()
	lab.telemetry.set_level(state.telemetry)
	lab.apply_weather()
	lab.apply_quality(scale_3d, _value("fps"))
	if lab.tire_effects:
		lab.tire_effects.call("set_quality", state.tracks)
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
	touch_id = -1
	held.clear()
	pad_direction = Vector2i.ZERO
	csv.button_pressed = lab.telemetry.recording
	if lab.driver:
		_pad_status()
	before = state.duplicate()
	if bindings: bindings.saved = bindings.keys.duplicate()
	previous_lights = lab.headlights
	previous_water = lab.road_water
	if lab.has_method("pool_level"):
		previous_pool = lab.pool_level()
	previous_cycle_night = lab.cycle_night
	previous_high = lab.road_lights.high
	previous_phase = lab.get_node("Night").get_cycle_phase()
	if lab.has_method("weather_snapshot"): previous_weather = lab.weather_snapshot()
	lab.pause_game(true)
	show()
	Motion.fade(sheet,0.2,0.32)
	Motion.fade(poster,0.29,0.12)
	_section(CATEGORIES.size() - 1)
	preset.grab_focus()
	_describe("preset")

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_APPLICATION_FOCUS_OUT]:
		wait_vertical_release = false
		stick_x = 0
		preview.pointer = -1
		pad_direction = Vector2i.ZERO
		touch_id = -1
		mouse_field = null
		touch_field = null
		held.clear()
	if what == NOTIFICATION_APPLICATION_PAUSED and visible:
		csv.button_pressed = false

func _begin_pick(option: OptionButton) -> void:
	if option.disabled or confirmation.visible or editing: return
	items.clear()
	for i in option.item_count:
		if option.is_item_disabled(i): continue
		items.add_item(option.get_item_text(i))
		items.set_item_metadata(items.item_count-1,i)
	if items.item_count == 0: return
	var index := 0
	for i in items.item_count:
		if items.get_item_metadata(i) == option.selected: index = i
	editing = option
	picker.show()
	Motion.fade(items,0.14,0.3)
	_place_list()
	items.grab_focus()
	items.select(index)
	items.ensure_current_is_visible()
	_describe_choice(index)

func _place_list() -> void:
	if not editing: return
	var field := editing.get_global_rect()
	field.position -= picker.global_position
	var hint_top := info.global_position.y - picker.global_position.y
	var below := minf(picker.size.y,hint_top) - field.end.y - 6
	var above := field.position.y - safe_rect.position.y - 6
	var height := mini(400, 44 * items.item_count + 12)
	var up := above > below
	items.size = Vector2(minf(field.size.x,safe_rect.size.x), minf(height, above if up else below))
	items.position = Vector2(clampf(field.position.x,safe_rect.position.x,safe_rect.end.x-items.size.x),
		field.position.y-items.size.y-3 if up else field.end.y+3)
	items.ensure_current_is_visible()

func _finish_pick(confirm: bool) -> void:
	if not editing: return
	var option := editing
	var selected := items.get_selected_items()
	var index: int = -1 if selected.is_empty() else items.get_item_metadata(selected[0])
	editing = null
	pad_direction = Vector2i.ZERO
	picker.hide()
	option.grab_focus()
	if confirm and index >= 0 and not option.is_item_disabled(index) and index != option.selected:
		option.select(index)
		option.item_selected.emit(index)
	_describe("preset" if option==preset else controls.find_key(option))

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
				_describe_choice(next)
				break
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus and focus.get_parent() == tabs:
		var tab_index := focus.get_index()
		var target := tab_index + dir.x + dir.y*tabs.columns
		if target < 0 and dir.y:
			preset.grab_focus()
			pad_direction = Vector2i.ZERO
		elif target >= tabs.get_child_count() and dir.y:
			_section(tab_index)
		elif target >= 0 and target < tabs.get_child_count():
			tabs.get_child(target).grab_focus()
		return
	if focus and focus.get_parent() == heading:
		if dir.y > 0 and preview.device == "gamepad":
			tabs.get_child(section_index).grab_focus()
			wait_vertical_release = pad_direction.y!=0
			pad_direction = Vector2i.ZERO
			return
		if dir.y < 0: return
		if dir.x:
			var buttons := [preset,compare]
			if tuning: buttons.append(tuning)
			buttons[clampi(buttons.find(focus)+dir.x,0,buttons.size()-1)].grab_focus()
			return
	var index := pad_rows.find(focus)
	if index < 0:
		preset.grab_focus()
		return
	if dir.x and focus is Field:
		focus.step(dir.x)
		return
	for i in pad_rows.size():
		index = posmod(index + dir.x + dir.y,pad_rows.size())
		var row := pad_rows[index] as BaseButton
		if row.is_visible_in_tree() and not row.disabled and row.focus_mode != FOCUS_NONE:
			if dir.y < 0 and scroll.is_ancestor_of(focus) and not scroll.is_ancestor_of(row):
				tabs.get_child(section_index).grab_focus()
				wait_vertical_release = pad_direction.y!=0
				pad_direction = Vector2i.ZERO
				return
			row.grab_focus()
			if scroll.is_ancestor_of(row): scroll.ensure_control_visible(row)
			return

func _process(dt: float) -> void:
	if comparing and preview.split and stick_x:
		preview.move(stick_x*dt*0.68)
	if not visible or pad_direction == Vector2i.ZERO: return
	pad_delay -= dt
	if pad_delay <= 0.0:
		_navigate(pad_direction)
		pad_delay = 0.105

# DrivingLab also emulates a mouse. Handle the original touch only, so a drag
# starting on an option cannot open the list or select an item on press.
func _touch(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed and not event.canceled:
		if touch_id >= 0: return
		touch_id = event.index
		touch_origin = event.position
		touch_scrolled = false
		touch_field = null
		pad_direction = Vector2i.ZERO
		touch_scroll_start = items.get_v_scroll_bar().value if editing else scroll.scroll_vertical
		return
	if event.index != touch_id: return
	var point: Vector2 = event.position
	var delta := point-touch_origin
	if not touch_scrolled and delta.length() > 14.0:
		touch_scrolled = true
		if absf(delta.x)>absf(delta.y) and not editing and not confirmation.visible:
			var field := _field_at(touch_origin)
			if field and not field.binary:
				touch_field = field
				field.grab_focus()
	if touch_field:
		if event is InputEventScreenDrag or not event.canceled: touch_field.point(point.x)
		if event is InputEventScreenTouch:
			touch_id = -1
			touch_field = null
		return
	if event is InputEventScreenDrag:
		if not touch_scrolled or confirmation.visible: return
		var offset := touch_scroll_start + touch_origin.y - point.y
		if editing:
			if items.get_global_rect().has_point(touch_origin):
				items.get_v_scroll_bar().value = offset
		elif scroll.is_visible_in_tree() and scroll.get_global_rect().has_point(touch_origin):
			scroll.scroll_vertical = roundi(offset)
		return
	touch_id = -1
	if event.canceled or touch_scrolled: return
	if editing:
		if not items.get_global_rect().has_point(point):
			_finish_pick(false)
			return
		var index := items.get_item_at_position(point - items.global_position, true)
		if index >= 0 and not items.is_item_disabled(index):
			items.select(index)
			_finish_pick(true)
		return
	if not confirmation.visible and tabs.visible:
		for tab in tabs.get_children():
			var area: Rect2 = tab.get_global_rect()
			if area.has_point(point) and area.has_point(touch_origin):
				_section(tab.get_index())
				return
	for node in (choices if confirmation.visible else pad_rows):
		var button := node as BaseButton
		if not button.is_visible_in_tree() or button.disabled: continue
		if scroll.is_ancestor_of(button) and not scroll.get_global_rect().has_point(point): continue
		if rt_fold and rt_fold.is_ancestor_of(button) and not rt_fold.get_global_rect().has_point(point): continue
		var rect := button.get_global_rect()
		if rect.has_point(point) and rect.has_point(touch_origin):
			button.grab_focus()
			if button is Field:
				button.tap(point.x)
			else:
				_accept()
			return

func _field_at(point: Vector2) -> Field:
	if not scroll.is_visible_in_tree() or not scroll.get_global_rect().has_point(point): return null
	for field: Field in controls.values():
		if rt_fold and rt_fold.is_ancestor_of(field) and not rt_fold.get_global_rect().has_point(point): continue
		if field.is_visible_in_tree() and not field.disabled and field.get_global_rect().has_point(point):
			return field
	return null

func _input(event: InputEvent) -> void:
	if not visible or assignments_panel.visible: return
	if bindings and bindings.pending!="":
		get_viewport().set_input_as_handled()
		bindings.capture(event,info)
		return
	if event is InputEventScreenTouch:
		mouse_field = null
		_shortcuts("touch")
	elif event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value)>.65): _shortcuts("gamepad")
	elif event is InputEventKey or (event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION): _shortcuts("keyboard")
	if comparing:
		get_viewport().set_input_as_handled()
		if event is InputEventJoypadMotion or event is InputEventJoypadButton:
			if lab.pad >= 0 and event.device != lab.pad: return
			if event is InputEventJoypadMotion:
				if event.axis == JOY_AXIS_LEFT_X:
					stick_x = event.axis_value if absf(event.axis_value) > 0.22 else 0.0
				return
			if not event.pressed:
				held.erase(event.button_index)
				return
			if held.has(event.button_index): return
			held[event.button_index] = true
		if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION: return
		preview.handle(event)
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		get_viewport().set_input_as_handled()
		_touch(event)
		return
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey or event is InputEventJoypadButton:
		mouse_field = null
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton:
		touch_id = -1
		touch_field = null
	if event is InputEventMouseMotion and mouse_field:
		get_viewport().set_input_as_handled()
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT: mouse_field.point(event.position.x)
		else: mouse_field = null
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not editing and not confirmation.visible:
		if event.pressed:
			var field := _field_at(event.position)
			if field:
				get_viewport().set_input_as_handled()
				field.grab_focus()
				if field.tap(event.position.x): mouse_field = field
				return
		elif mouse_field:
			mouse_field = null
			get_viewport().set_input_as_handled()
			return
	if event is InputEventJoypadMotion or event is InputEventJoypadButton:
		get_viewport().set_input_as_handled()
		if lab.pad >= 0 and event.device != lab.pad: return
		if event is InputEventJoypadMotion:
			if event.axis not in [JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y]: return
			if event.axis == JOY_AXIS_LEFT_Y and wait_vertical_release:
				if absf(event.axis_value)<0.36: wait_vertical_release = false
				return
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
			JOY_BUTTON_LEFT_STICK: actions.get_child(1).pressed.emit()
			JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
				_step_section(-1 if event.button_index == JOY_BUTTON_LEFT_SHOULDER else 1)
			JOY_BUTTON_Y: _compare()
			JOY_BUTTON_X:
				if tuning: tuning.pressed.emit()
			JOY_BUTTON_DPAD_UP: _navigate(Vector2i.UP)
			JOY_BUTTON_DPAD_DOWN: _navigate(Vector2i.DOWN)
			JOY_BUTTON_DPAD_LEFT: _navigate(Vector2i.LEFT)
			JOY_BUTTON_DPAD_RIGHT: _navigate(Vector2i.RIGHT)
			JOY_BUTTON_A: _accept()
		return
	if not event is InputEventKey: return
	var code: Key = event.keycode if event.keycode else event.physical_keycode
	if editing or confirmation.visible or code in [KEY_F1,KEY_F5,KEY_F10,KEY_ESCAPE,KEY_ENTER,KEY_KP_ENTER,KEY_SPACE,KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT,KEY_TAB,KEY_PAGEUP,KEY_PAGEDOWN]:
		get_viewport().set_input_as_handled()
		if not event.pressed: return
		pad_direction = Vector2i.ZERO
		match code:
			KEY_F1, KEY_F10:
				if not event.echo and not editing and not confirmation.visible:
					actions.get_child(1 if code==KEY_F1 else 2).pressed.emit()
			KEY_F5:
				if not event.echo and not editing and not confirmation.visible: _compare()
			KEY_ESCAPE:
				if not event.echo: _request_exit()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if not event.echo: _accept()
			KEY_UP: _navigate(Vector2i.UP)
			KEY_DOWN: _navigate(Vector2i.DOWN)
			KEY_LEFT: _navigate(Vector2i.LEFT)
			KEY_RIGHT: _navigate(Vector2i.RIGHT)
			KEY_PAGEUP, KEY_PAGEDOWN:
				if not editing and not confirmation.visible: _step_section(-1 if code == KEY_PAGEUP else 1)
			KEY_TAB: _navigate(Vector2i.UP if event.shift_pressed else Vector2i.DOWN)

func _accept() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if editing:
		_finish_pick(true)
	elif confirmation.visible:
		if choices.has(focus): focus.pressed.emit()
	elif focus and focus.get_parent()==tabs:
		_section(focus.get_index())
	elif focus is Field and focus.binary:
		focus.choose(1-focus.selected)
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
	if bindings:
		bindings.keys = bindings.saved.duplicate()
		bindings.refresh()
	lab.road_water = previous_water
	lab.last_weather = state.weather
	lab.cycle_night = previous_cycle_night
	if not previous_weather.is_empty(): lab.restore_weather_snapshot(previous_weather)
	_apply()
	if lab.has_method("restore_pool_level"):
		lab.restore_pool_level(previous_pool)
	if state.night == 4:
		lab.get_node("Night").restore_cycle_phase(previous_phase)
	if lab.headlights != previous_lights:
		lab.lights()
	if lab.road_lights.high != previous_high:
		lab.toggle_high()
	csv.button_pressed = lab.telemetry.recording
	hide()
	if not return_to_shell:
		lab.pause_game(false)
	closed.emit(false)

func _config() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.set_value("lab","version",VERSION)
	cfg.set_value("lab","presentation_v2",true)
	for key in state: cfg.set_value("lab",key,state[key])
	for key in ASSIST_KEYS: cfg.set_value("lab", "custom_" + key, custom_assists.get(key, DEFAULTS[key]))
	if bindings:
		for action in bindings.keys: cfg.set_value("foot",action,bindings.keys[action])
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
	var reload: bool = before.physics_model != state.physics_model or lab.vehicle_id != state.vehicle or before.get("passengers",0) != state.passengers or before.get("cargo",0) != state.cargo
	if return_to_shell:
		closed.emit(reload)
		return
	lab.pause_game(false)
	closed.emit(reload)
	if reload:
		if lab.has_method("select_map"):
			get_tree().set_meta("resume_map",lab.map_index)
		get_tree().set_meta("resume_csv", csv.button_pressed)
		get_tree().call_deferred("reload_current_scene")
	elif csv.button_pressed != lab.telemetry.recording:
		lab.telemetry.toggle_recording()

