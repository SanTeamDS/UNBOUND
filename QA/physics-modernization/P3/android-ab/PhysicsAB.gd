extends Node
## Isolated physics playtest only. Never present in the production checkout.
## The two feature gates are latched before creating a new DrivingLab scene.
const FACTORS := ["Шины","Мягкое контрруление","Связка шин + контрруление"]
const PACKAGE := "org.teamds.unbound.physqa.r2b20261229"
const PATCH_SHA := "dbb28dd523e274700d0b12bd2dba54acf8a13e976a4514aba35450b3a648aeae"
const HZ := 15
const MAX_SAMPLES := 4500
var experimental_tires := false
var experimental_counter := false
var lab: Node
var hud_button: Button
var overlay: ColorRect
var selector: OptionButton
var title: Label
var hint: Label
var label_a: Button
var label_b: Button
var reveal_button: Button
var new_button: Button
var close_button: Button
var session := ""
var factor := -1
var candidate_label := -1 # deliberately hidden until both labels have been tried
var label := -1
var attempts := [0,0]
var revealed := false
var new_requested := false
var switching := false
var panel_open := false
var case_config: ConfigFile
var case_state: Dictionary = {}
var case_course := false
var case_camera := 0
var case_path := ""
var trial := 0
var recording: FileAccess
var frame := 0
var samples := 0
var settings_changed := false
var events_path := ""
var current_feedback := ""
var logger_fault := false
var rollback := {}

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	_build_panel()
	print("QA_AB_STOCK_DEFAULT ", not experimental_tires and not experimental_counter, " ", PACKAGE)

func _skin(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(16)
	style.set_content_margin_all(18)
	return style

func _text(parent: Node, s: String, font_size := 21) -> Label:
	var item := Label.new()
	item.text = s
	item.add_theme_font_size_override("font_size",font_size)
	item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(item)
	return item

func _button(parent: Node, s: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = s
	b.custom_minimum_size = Vector2(0,58)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size",21)
	parent.add_child(b)
	b.pressed.connect(action)
	return b

func _build_panel() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 40
	add_child(layer)
	overlay = ColorRect.new()
	layer.add_child(overlay)
	overlay.color = Color("101923e8")
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(680,0)
	panel.add_theme_stylebox_override("panel",_skin(Color("172537")))
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",10)
	panel.add_child(column)
	title = _text(column,"UNBOUND • Слепое сравнение",29)
	selector = OptionButton.new()
	selector.custom_minimum_size.y = 56
	selector.add_theme_font_size_override("font_size",22)
	for s in FACTORS:
		selector.add_item(s)
	column.add_child(selector)
	selector.item_selected.connect(_factor_changed)
	hint = _text(column,"",19)
	var launch := HBoxContainer.new()
	launch.add_theme_constant_override("separation",10)
	column.add_child(launch)
	label_a = _button(launch,"Старт A",_choose.bind(0))
	label_b = _button(launch,"Старт B",_choose.bind(1))
	var options := HBoxContainer.new()
	options.add_theme_constant_override("separation",10)
	column.add_child(options)
	new_button = _button(options,"Новая пара",_new_requested)
	reveal_button = _button(options,"Раскрыть A/B",_reveal)
	close_button = _button(column,"Назад к машине",_close_panel)
	overlay.hide()

func attach_lab(scene: Node) -> void:
	# The existing HUD's layout manages safe areas and toolbar scale.
	if not is_instance_valid(scene) or not scene.has_method("pause_game"):
		return
	if is_instance_valid(lab) and lab != scene and not switching:
		settings_changed = true
		_finish_trial("external_scene_change")
	lab = scene
	hud_button = scene.hud._button("QA A/B",126,"Слепое сравнение при полной остановке",request_panel.bind(scene))
	scene.hud._layout()
	_after_load.call_deferred(scene)

func _after_load(scene: Node) -> void:
	if not is_instance_valid(scene) or lab != scene:
		return
	if switching:
		if case_course != scene.has_node("TestCourse"):
			scene.toggle_course()
		scene.set_view(case_camera)
		# No active pedal/steering samples carry over between A and B.
		scene.pause_game(true)
		_check_active()
		if logger_fault:
			switching = false
			panel_open = true
			new_requested = true
			overlay.show()
			_refresh_panel()
			return
		_begin_recording()
		switching = false
		scene.pause_game(false)
	elif trial > 0 and label >= 0:
		# Changing model from the normal menu invalidates the blind pair; the
		# next QA launch will recapture the case or restore the fixed settings.
		settings_changed = true
		_finish_trial("external_reload")
		current_feedback = "Настройки изменились. Начните новую пару."
	scene.hud._layout()

func _is_safe(scene: Node) -> bool:
	if not is_instance_valid(scene) or not scene.is_inside_tree() or not ("car" in scene) or not is_instance_valid(scene.car) or not scene.car.is_inside_tree():
		return false
	var body: RigidBody3D = scene.car
	return body.linear_velocity.length() <= 0.45 and body.angular_velocity.length() <= 0.15 \
		and body.global_basis.y.normalized().dot(Vector3.UP) > 0.95 and absf(float(body.get("throttle"))) < 0.08

func request_panel(scene: Node) -> void:
	if switching or panel_open or scene != lab or not _is_safe(scene):
		return
	if scene.menu.visible or scene.radial.visible:
		return
	scene.pause_game(true)
	panel_open = true
	overlay.show()
	if factor >= 0:
		selector.select(factor)
	_refresh_panel()

func _factor_changed(_index: int) -> void:
	new_requested = true
	current_feedback = ""
	_refresh_panel()

func _new_requested() -> void:
	new_requested = true
	current_feedback = ""
	_refresh_panel()

func _refresh_panel() -> void:
	if session.is_empty() or new_requested or selector.selected != factor or revealed:
		title.text = "UNBOUND • Новая слепая пара"
		hint.text = "A/B назначаются случайно. Текущие машина, погода, режим и помощники будут зафиксированы для обоих вариантов."
		if selector.selected == 1:
			hint.text += " Контрруление «Мягко» будет одинаково выбрано на обоих заездах."
	else:
		title.text = "Пара %s • %s" % [session,FACTORS[factor]]
		hint.text = "Заезды A: %d / B: %d. Каждый старт заново загружает тот же автомобиль, настройки и полигон." % attempts
		if label >= 0:
			hint.text += " Сейчас: " + ["A","B"][label] + "."
		if settings_changed:
			hint.text += " Параметры менялись: этот заезд не считать сопоставимым."
	if not current_feedback.is_empty():
		hint.text += "\n" + current_feedback
	reveal_button.disabled = revealed or session.is_empty() or attempts[0]<1 or attempts[1]<1 or new_requested or selector.selected != factor
	label_a.disabled = switching
	label_b.disabled = switching

func _close_panel() -> void:
	if switching:
		return
	panel_open = false
	overlay.hide()
	if is_instance_valid(lab):
		lab.pause_game(false)

func _session_start(selected_factor: int) -> bool:
	_finish_trial("new_pair")
	factor = selected_factor
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	candidate_label = rng.randi_range(0,1)
	session = "%s-%04x" % [Time.get_datetime_string_from_system().replace("-","").replace(":","").replace("T",""), rng.randi_range(0,65535)]
	case_path = "user://physics_ab/"+session
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(case_path)) or DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(case_path)) != OK:
		current_feedback = "Ошибка создания журнала. Заезд не запущен."
		session = ""
		return false
	events_path = case_path+"/session.jsonl"
	# Map is stored privately in QA logs but never displayed until Reveal.
	var file := FileAccess.open(case_path+"/mapping.json",FileAccess.WRITE)
	if not file:
		current_feedback = "Ошибка создания карты A/B."
		session = ""
		return false
	file.store_string(JSON.stringify({"session":session,"factor":FACTORS[factor],"experimental_label":["A","B"][candidate_label],"package":PACKAGE,"patch_sha":PATCH_SHA}))
	file.close()
	case_state = lab.menu.state.duplicate(true)
	case_state["vehicle"] = lab.vehicle_id
	# Avoid preset reapplying a different set of settings; keep every saved
	# value exactly as shown in the existing settings UI.
	case_state["preset"] = 7
	if factor == 1:
		case_state["aid_counter"] = 3
	case_config = lab.menu._config()
	for k in case_state:
		case_config.set_value("lab",k,case_state[k])
	case_course = lab.has_node("TestCourse")
	case_camera = lab.camera_mode
	attempts = [0,0]
	trial = 0
	label = -1
	revealed = false
	settings_changed = false
	new_requested = false
	_event({"event":"pair","factor":FACTORS[factor],"model":lab.vehicle_id,"config":case_state,"course":case_course,"camera":case_camera})
	return true

func _choose(chosen: int) -> void:
	if switching or not panel_open or not is_instance_valid(lab) or not _is_safe(lab):
		return
	if not OS.is_debug_build():
		current_feedback = "Требуется QA debug-сборка."
		_refresh_panel()
		return
	if session.is_empty() or new_requested or selector.selected != factor or revealed:
		if not _session_start(selector.selected):
			_refresh_panel()
			return
	if case_config == null or case_config.save(lab.menu.profile_path) != OK:
		current_feedback = "Ошибка сохранения настроек пары."
		_refresh_panel()
		return
	_finish_trial("next_trial")
	rollback = {"tires":experimental_tires,"counter":experimental_counter,"label":label}
	var candidate: bool = chosen == candidate_label
	experimental_tires = candidate and factor in [0,2]
	experimental_counter = candidate and factor in [1,2]
	label = chosen
	trial += 1
	settings_changed = false
	logger_fault = false
	current_feedback = ""
	switching = true
	panel_open = false
	overlay.hide()
	# The car and driver are already paused. Only new Wheel and Controller
	# objects read the latched flags; never patch a moving chassis in place.
	_reload.call_deferred()

func _reload() -> void:
	var error := get_tree().reload_current_scene()
	if error != OK:
		experimental_tires = rollback.tires
		experimental_counter = rollback.counter
		label = rollback.label
		switching = false
		current_feedback = "Перезапуск сцены не удался."
		panel_open = true
		overlay.show()
		_refresh_panel()

func _check_active() -> void:
	if not is_instance_valid(lab) or not is_instance_valid(lab.car):
		logger_fault = true
		return
	for w in lab.car.wheels:
		if (w._p1_curve != null) != experimental_tires:
			logger_fault = true
	if lab.car.p3_counter_strength != experimental_counter:
		logger_fault = true
	if logger_fault:
		push_error("QA AB feature gate mismatch")
		current_feedback = "Несовпадение экспериментальных флагов! Не учитывать заезд."

func _event(item: Dictionary) -> void:
	if events_path.is_empty():
		return
	var f := FileAccess.open(events_path,FileAccess.READ_WRITE if FileAccess.file_exists(events_path) else FileAccess.WRITE)
	if not f:
		logger_fault = true
		return
	f.seek_end()
	item["utc_from_device"] = Time.get_datetime_string_from_system(true)
	item["session"] = session
	f.store_line(JSON.stringify(item))
	f.close()

func _begin_recording() -> void:
	frame = 0
	samples = 0
	recording = FileAccess.open("%s/trial_%03d_%s.csv" % [case_path,trial,["A","B"][label]],FileAccess.WRITE)
	if not recording:
		logger_fault = true
		current_feedback = "Не удалось записать CSV заезда."
	else:
		var h := ["tick","label","speed_mps","beta_deg","yaw_rad_s","gear","rpm","steer","gas","brake","hand","rack_rad","counter_rad","esc","tcs"]
		for w in ["FL","FR","RL","RR"]:
			for field in ["Fx_N","Fy_N","Fz_N","limit_N","slip","alpha_rad","ground"]:
				h.append(w+"_"+field)
		recording.store_csv_line(PackedStringArray(h))
	attempts[label] += 1
	_event({"event":"trial_start","trial":trial,"label":["A","B"][label],"factor":FACTORS[factor],"model":lab.vehicle_id,"weather":lab.menu.state.weather,"drive":lab.car.drive_mode,"actual_tires":experimental_tires,"actual_counter":experimental_counter,"debug":OS.is_debug_build(),"gate_verified":not logger_fault})

func _finish_trial(why: String) -> void:
	if not recording:
		return
	recording.flush()
	if recording.get_error() != OK:
		logger_fault = true
	recording.close()
	recording = null
	_event({"event":"trial_end","trial":trial,"label":["A","B"][label],"samples":samples,"reason":why,"settings_unchanged":not settings_changed,"capture_ok":not logger_fault})

func _reveal() -> void:
	if reveal_button.disabled or not panel_open:
		return
	_finish_trial("operator_reveal")
	revealed = true
	_event({"event":"reveal","experimental_label":["A","B"][candidate_label]})
	current_feedback = "Расшифровка: %s — эксперимент, %s — штатная модель. Для нового слепого теста начните новую пару." % [["A","B"][candidate_label],["A","B"][1-candidate_label]]
	_refresh_panel()

func _process(_dt: float) -> void:
	if not is_instance_valid(hud_button) or not hud_button.is_inside_tree() or not is_instance_valid(lab) or not lab.is_inside_tree():
		return
	var safe := _is_safe(lab) and not switching
	hud_button.disabled = not safe
	var text := "QA A/B"
	if label>=0:
		text = "QA • "+["A","B"][label]
	if not safe:
		text = "QA • стоп"
	if hud_button.text != text:
		hud_button.text = text

func _physics_process(_dt: float) -> void:
	if not recording or not is_instance_valid(lab) or not lab.is_inside_tree() or not is_instance_valid(lab.car) or not lab.car.is_inside_tree() or get_tree().paused:
		return
	var c = lab.car
	frame += 1
	if frame % 4 != 0:
		return
	if lab.menu.state != case_state or lab.has_node("TestCourse") != case_course or lab.camera_mode != case_camera:
		settings_changed = true
	var v: Vector3 = c.global_basis.inverse()*c.linear_velocity
	var row := [frame,["A","B"][label],sqrt(v.x*v.x+v.z*v.z),rad_to_deg(atan2(v.x,maxf(0.01,absf(v.z)))),c.angular_velocity.y,c.gear,c.rpm,c.steer,c.throttle,c.brake,c.handbrake,c.steering,c.correction,c.stability,int(c.traction_control)]
	for w in c.wheels:
		row.append_array([w.force.x,w.force.y,w.load_n,w.limit_n,w.slip,w.slip_angle,int(w.grounded)])
	var values := PackedStringArray()
	for x in row:
		values.append(str(x))
	recording.store_csv_line(values)
	samples += 1
	if samples % 150 == 0:
		recording.flush()
	if samples >= MAX_SAMPLES:
		_finish_trial("300s_limit")

func _exit_tree() -> void:
	_finish_trial("application_exit")
