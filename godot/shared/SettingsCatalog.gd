extends RefCounted
## Option definitions shared by the launch menu, settings and telemetry.
const LaunchFlags := preload("res://shared/LaunchFlags.gd")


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

static func profile_for(is_mobile: bool) -> String:
	return "user://settings_mobile.cfg" if is_mobile else "user://settings_pc.cfg"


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
static var GROUPS := _fx_groups({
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
		"Машина и загрузка":["physics_model","camera_model","vehicle","passengers","cargo"],
		"Вождение и трансмиссия":["drive","manual","ackermann"],
	},
})
# UNBOUND City Audio FX: rows, defaults and feedback only when the stage is enabled.
static func _fx_groups(groups:Dictionary)->Dictionary:
	if LaunchFlags.audio_enabled():
		groups["Звук"]["Мир и интерфейс"]=["master_volume","ambience_volume","foley_volume","equipment_volume","ui_volume","room_fx","field_fx"]
	return groups

static func defaults()->Dictionary:
	var values:=DEFAULTS.duplicate()
	if LaunchFlags.audio_enabled():
		values.merge({"master_volume":10,"ambience_volume":7,"foley_volume":8,"equipment_volume":9,"ui_volume":6,"field_fx":1,"room_fx":1})
	return values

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
	"weather_fx":"Меняет детализацию облаков, дождя и брызг. На минимуме вспышки грозы отключены.",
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
	"ambience_volume":["Окружение и дождь",LEVELS],
	"master_volume":["Общая громкость",LEVELS],
	"foley_volume":["Движение персонажа",LEVELS],
	"equipment_volume":["Снаряжение",LEVELS],
	"room_fx":["Отражения звука",OFF_ON],
	"ui_volume":["Интерфейс",LEVELS],
	"field_fx":["Пыль и брызги под ногами",OFF_ON],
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
	"camera_model":["Камера автомобиля",["UNBOUND","RC12"]],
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
}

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
	"camera_model":0,"physics_model":0,"vehicle":0,"passengers":0,"cargo":0,"drive":0,"telemetry":0,"manual":0,"steering":0,"tracks":2,"stats":0,"filter":1,"sharpness":2,
	"vsync":1,"contact":1,"exposure":2,"fov":2,"sens":2,"pad_sens":2,"touch_sens":2,"touch":0,
	"left":0,"size":2,"opacity":2,"steer":1,"ackermann":4,"return":1
}

static func migration_keys(cfg: ConfigFile, is_mobile: bool) -> Array:
	var saved = cfg.get_value("lab", "preset", -1)
	if not (saved is int and saved >= 0 and saved < PROFILES.size() and saved != CUSTOM) or (saved < 3) == is_mobile:
		return []
	var keys := ["stats","night","weather","wipers","fov"]
	for section in ["Управление","Помощники","Звук","Автомобиль"]:
		if CATEGORIES.has(section):
			keys.append_array(CATEGORIES[section])
	return keys
