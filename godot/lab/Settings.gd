extends Control

const Hud = preload("res://lab/Hud.gd")
const PATH := "user://settings.cfg"
const NAMES := ["Телефон · Экономия","Телефон · Баланс","Телефон · Качество","ПК · Низкий","ПК · Средний","ПК · Высокий","ПК · Ультра","Пользовательский"]
const PROFILE_KEYS := ["fps","scale","aa","shadow","distance","split","ao","ssr","glow","soft","lod","coat"]
const PROFILES := [
	[0,1,1,0,0,0,0,0,0,0,0,0],
	[2,3,2,1,0,1,0,0,0,0,1,0],
	[2,3,3,2,2,1,0,0,1,0,2,1],
	[2,2,1,1,1,1,0,0,0,0,1,0],
	[2,3,3,3,1,2,1,0,0,0,3,1],
	[4,3,3,3,2,2,1,1,1,0,3,1],
	[2,3,3,3,3,2,2,1,1,1,3,1]]
const OFF_ON := ["Выкл.","Вкл."]
const LEVELS := [0,10,20,30,40,50,60,70,80,90,100]
const ROWS := {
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
	"filter":["Фильтр ниже 100%",["Билинейный","FSR 1.0"]],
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
	"vehicle":["Автомобиль при продолжении",["Sport · RWD","Hatch · FWD"]],
	"drive":["Режим вождения",["Комфорт","Спорт","Дрифт"]],
	"manual":["Коробка передач",["Автомат","Ручная"]],
	"steering":["Сенсорный руль",["Кнопки","Аналоговый"]],
	"touch":["Сенсорные кнопки",["Авто","Показывать","Скрыть с геймпадом"]],
	"left":["Леворукая раскладка",OFF_ON],
	"size":["Размер кнопок",[0.7,0.85,1.0,1.15,1.3]],
	"opacity":["Видимость кнопок",[0.35,0.55,0.76,1.0]],
	"steer":["Скорость руля",[2.0,3.2,4.5,6.0]],
	"return":["Возврат руля",[3.0,5.5,7.5,10.0]],
	"deadzone":["Мёртвая зона стиков",[0.05,0.1,0.14,0.2,0.3]],
	"trigger_zone":["Мёртвая зона курков",[0.0,0.03,0.05,0.1,0.15]],
	"bumpers":["Кнопки LB / RB",["Дворники / дальний","Тормоз / газ"]]}
var pad_info := Label.new()
var lab: Node
var stats := preload("res://lab/FrameStats.gd").new()
const DEFAULTS := {
	"wipers":0,"adaptive":0,"mirrors":1,
	"night":0,"weather":0,"weather_fx":1,
	"motion":10,"engine_volume":8,"road_volume":7,"effects_volume":8,
	"vehicle":0,"drive":0,"manual":0,"steering":0,"tracks":2,"stats":0,"filter":1,"sharpness":2,
	"vsync":1,"contact":1,"exposure":2,"fov":2,"sens":2,"touch":0,
	"left":0,"size":2,"opacity":2,"steer":1,"return":1,"deadzone":2,"trigger_zone":2,"bumpers":0
}
var state := DEFAULTS.duplicate()
var before: Dictionary
var previous_lights := false
var previous_water := 0.0
var previous_cycle_night := false
var previous_phase := 0.0
var previous_high := false
var controls := {}
var preset := OptionButton.new()
var forward := RenderingServer.get_current_rendering_method()=="forward_plus"
var default_profile := 1 if OS.has_feature("mobile") else 4

func setup(scene: Node) -> void:
	lab = scene
	stats.hide()
	lab.hud.add_child(stats)
	process_mode = PROCESS_MODE_WHEN_PAUSED
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	hide()
	_profile(default_profile)
	var cfg := ConfigFile.new()
	if cfg.load(PATH)==OK:
		_restore(cfg)
	_build()
	_apply()

func _restore(cfg: ConfigFile) -> void:
	if cfg.get_value("lab","version",0)!=1:
		return
	for key in state:
		var value = cfg.get_value("lab",key,state[key])
		var limit: int = 7 if key=="preset" else ROWS[key][1].size()-1
		if value is int and value>=0 and value<=limit:
			state[key] = value
	var saved = cfg.get_value("lab","preset",null)
	if saved is int and saved>=0 and saved<PROFILES.size():
		var limit: int = state.fps
		_profile(saved)
		if state.adaptive == 2 and cfg.has_section_key("lab","fps"):
			state.fps = limit

func _profile(index: int) -> void:
	state.preset = index
	state.weather_fx = [0,1,2,0,1,2,2][index]
	state.mirrors = [0,1,1,0,1,2,2][index]
	for i in PROFILES[index].size():
		state[PROFILE_KEYS[i]] = PROFILES[index][i]

func choose_profile(index: int) -> void:
	if index >= 0 and index < PROFILES.size() and state.adaptive == 2 and state.preset != index:
		var limit: int = state.fps
		_profile(index)
		state.fps = limit
		_apply()

func _build() -> void:
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_and_offsets_preset(PRESET_CENTER_RIGHT)
	panel.offset_left = -522
	panel.offset_right = -20
	panel.offset_top = -332
	panel.offset_bottom = 332
	var style := Hud.box(Color("101923fa"),20)
	style.set_content_margin_all(22)
	panel.add_theme_stylebox_override("panel",style)
	var stack := VBoxContainer.new()
	panel.add_child(stack)
	stack.add_theme_constant_override("separation",12)
	var title := Label.new()
	title.text = "Пауза     /     Настройки"
	title.add_theme_font_size_override("font_size",26)
	stack.add_child(title)
	stack.add_child(preset)
	preset.custom_minimum_size.y = 46
	for n in NAMES: preset.add_item(n)
	preset.set_item_disabled(7,true)
	preset.item_selected.connect(func(i: int): _profile(i); _apply())
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	stack.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(list)
	var order := ROWS.keys()
	order.erase("vehicle")
	order.push_front("vehicle")
	order.erase("filter")
	order.erase("sharpness")
	if forward:
		order.insert(order.find("aa"),"filter")
		order.insert(order.find("aa"),"sharpness")
	for key in order:
		if key=="drive" and not lab.driver: break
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
			hint.text += "\nBack — двигатель. В ручном режиме LB / RB — передачи вниз / вверх. Если на них педали, переключайте крестовиной ← / →. В ручном режиме для заднего хода выберите R через N и нажмите газ."
		if key in ["night","fps","shadow","lod","fov","engine_volume","drive"]:
			var header := Label.new()
			header.text = {"night":"ОКРУЖЕНИЕ","fps":"ЭКРАН","shadow":"СВЕТ И ТЕНИ","lod":"КАЧЕСТВО","fov":"КАМЕРА","engine_volume":"ЗВУК","drive":"УПРАВЛЕНИЕ"}[key]
			header.modulate = Hud.ORANGE
			header.custom_minimum_size.y = 38
			list.add_child(header)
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
			var percent: bool = key in ["scale","motion"] or key.ends_with("_volume")
			option.add_item("Без лимита" if key=="fps" and v==0 else str(v)+("%" if percent else ""))
			if key=="scale" and v>100 and OS.has_feature("mobile"):
				option.set_item_disabled(option.item_count-1,true)
		if key=="aa" and not forward: option.set_item_disabled(4,true)
		if key in ["ao","ssr","soft"] and not forward:
			option.disabled = true
			label.text += "\nНужен Forward+"
		option.item_selected.connect(_change.bind(key))
		controls[key] = option
	var actions := HBoxContainer.new()
	stack.add_child(actions)
	for action in [["Сброс",_defaults],["Отмена",_cancel],["Продолжить",_save]]:
		var button := Button.new()
		actions.add_child(button)
		button.text = action[0]
		button.custom_minimum_size.y = 50
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.pressed.connect(action[1])
		if button.text=="Продолжить":
			button.add_theme_stylebox_override("normal",Hud.box(Hud.ORANGE))
			button.add_theme_color_override("font_color",Hud.INK)

func _pad_status() -> void:
	var device: int = lab.driver.pad
	pad_info.text = "ГЕЙМПАД    /    " + (Input.get_joy_name(device) if device >= 0 else "Не подключён")

func _change(index: int,key: String) -> void:
	state[key] = index
	if key == "vehicle":
		controls.vehicle.select(index)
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
		state.preset = 7
	_apply()

func _defaults() -> void:
	state = DEFAULTS.duplicate()
	_profile(default_profile)
	_apply()

func _value(key: String):
	return ROWS[key][1][state[key]]

func _apply_feedback() -> void:
	lab.camera_motion = _value("motion") * 0.01
	lab.vehicle_audio.set_levels(_value("engine_volume") * 0.01, _value("road_volume") * 0.01, _value("effects_volume") * 0.01)

func _apply() -> void:
	_apply_feedback()
	stats.visible = bool(state.stats)
	if not forward:
		if state.aa==4: state.aa=3
		for k in ["ao","ssr","soft"]: state[k]=0
	preset.select(state.preset)
	for key in controls:
		controls[key].select(state[key])
	for key in ["distance","split","soft"]:
		controls[key].disabled = state.shadow==0 or (key=="soft" and not forward)
	var vp := get_viewport()
	Engine.max_fps = _value("fps")
	if DisplayServer.get_name()!="headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if state.vsync else DisplayServer.VSYNC_DISABLED)
	var scale_3d: float = _value("scale")*0.01
	if OS.has_feature("mobile"):
		scale_3d = minf(scale_3d,1.0)
	var fsr: bool = forward and scale_3d < 1.0 and state.filter == 1
	if forward:
		controls.filter.disabled = scale_3d >= 1.0
		controls.sharpness.disabled = not fsr
	if not fsr:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = scale_3d
	if fsr:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
		# RCAS uses attenuation in stops. Zero is the sharpest setting.
		vp.fsr_sharpness = [2.0,1.0,0.5,0.0][state.sharpness]
	vp.use_taa = state.aa==4
	vp.msaa_3d = [0,0,1,2,0][state.aa]
	vp.screen_space_aa = 1 if state.aa==1 else 0
	vp.mesh_lod_threshold = [4.0,2.0,1.0,0.5][state.lod]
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
	env.glow_intensity = 0.36
	if forward:
		env.ssao_enabled = state.ao>0
		env.ssao_intensity = 2.4 if state.ao==2 else 1.4
		env.ssr_enabled = bool(state.ssr)
	lab.get_node("Contact").visible = bool(state.contact)
	lab.get_node("Contact").mesh.material.set_shader_parameter("strength",0.36 if state.shadow else 0.72)
	lab.view.paint.set_shader_parameter("coat",0.85 if state.coat else 0.0)
	lab.base_fov = _value("fov")
	lab.camera.fov = lab.base_fov
	lab.sensitivity = _value("sens")
	lab.apply_mode(state.drive)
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
	preset.grab_focus()

func _input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("ui_cancel") or (event is InputEventJoypadButton and event.pressed and event.button_index==JOY_BUTTON_START)):
		get_viewport().set_input_as_handled()
		_save()

func _cancel() -> void:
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

func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("lab","version",1)
	for key in state: cfg.set_value("lab",key,state[key])
	var saved := cfg.save(PATH) == OK
	if not saved: push_warning("Не удалось сохранить настройки")
	hide()
	lab.pause_game(false)
	if saved and lab.hatch != bool(state.vehicle):
		get_tree().call_deferred("reload_current_scene")

