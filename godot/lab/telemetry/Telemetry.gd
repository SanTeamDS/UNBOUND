extends Control

const HZ := 15
const LIMIT := HZ * 300
const HISTORY := HZ * 4
const PANEL := Vector2(414, 304)
const Settings := preload("res://lab/Settings.gd")
const MODES := Settings.MODES
const CHANNELS := ["Газ", "Тормоз", "Ручник", "Руль", "Продольное", "Боковое", "Крен"]
const UNITS := ["%", "%", "%", "%", " g", " g", "°"]
const RANGES := [100, 100, 100, 100, 1.5, 1.5, 12]
const CORNERS := ["ПЛ", "ПП", "ЗЛ", "ЗП"]
const MINT := Color("60efac")
const SKY := Color("62bcff")
const AMBER := Color("ffac51")
const RED := Color("ff7069")
const MUTED := Color("b4c5d6")
const LINE := Color("ffffff25")
const COLORS := [MINT, RED, AMBER, SKY, MINT, SKY, AMBER]

var recording := false
var last_path := ""
var sample_count := 0
var level := 0
var _lab: Node
var _file: FileAccess
var _elapsed := 0.0
var _notice := ""
var _remaining := 0.0
var _values := PackedFloat32Array()
var _graphs: Array[PackedVector2Array] = []
var _box := StyleBoxFlat.new()

func bind(lab: Node) -> void:
	_lab = lab
	_lab.hud.visibility_changed.connect(_refresh)
	_refresh()

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_box.bg_color = Color("101923ee")
	_box.set_corner_radius_all(15)
	_box.set_border_width_all(1)
	_box.border_color = LINE
	_values.resize(CHANNELS.size())
	for i in CHANNELS.size():
		_graphs.append(PackedVector2Array())
	_refresh()

func set_level(index: int) -> void:
	level = clampi(index, 0, 2)
	if level != 1:
		for i in _graphs.size():
			_graphs[i].clear()
	_refresh()

func _refresh() -> void:
	var active := _lab != null and (level > 0 or recording or _remaining > 0)
	set_physics_process(active)
	visible = active and _lab.hud.visible
	queue_redraw()

func _supported() -> bool:
	return _lab.car.has_method("set_command") and _lab.car.wheels.size() == 4

func _message(value: String) -> void:
	_notice = value
	_remaining = 6
	_refresh()

func toggle_recording() -> void:
	if recording:
		_finish()
		return
	if not _supported():
		_message("Запись недоступна для этой машины")
		return
	var folder := DirAccess.open("user://")
	if not folder or folder.make_dir_recursive("telemetry") != OK:
		_message("Не удалось создать папку для CSV")
		return
	var stamp := Time.get_datetime_string_from_system().replace("-", "").replace(":", "").replace("T", "_")
	var stem := "user://telemetry/" + stamp
	var path := stem + ".csv"
	var suffix := 1
	while FileAccess.file_exists(path):
		path = "%s_%d.csv" % [stem, suffix]
		suffix += 1
	_file = FileAccess.open(path, FileAccess.WRITE)
	if not _file:
		_message("Не удалось открыть CSV для записи")
		return
	var header := "time_s,vehicle,mode,speed_kmh,rpm,gear,throttle_pct,brake_pct,handbrake_pct,steer_pct,forward_g,right_g,roll_deg,steering_deg,yaw_rate_deg_s"
	for corner in ["fl", "fr", "rl", "rr"]:
		for metric in ["travel_mm", "load_n", "slip_pct", "slip_angle_deg", "contact"]:
			header += "," + corner + "_" + metric
	for corner in ["fl", "fr", "rl", "rr"]:
		for metric in ["temp_c", "pressure_bar", "wear_pct", "aligning_nm", "camber_deg"]:
			header += "," + corner + "_" + metric
	header += ",steer_limit_deg,countersteer_deg,fl_steering_deg,fr_steering_deg"
	header += ",mass_kg,payload_kg,pitch_deg,front_load_n,rear_load_n,left_load_n,right_load_n"
	header += ",beta_deg,tcs_active,esc_cut_pct,rear_drive_nm,tcs_enabled,esc_enabled,counter_enabled,speed_enabled,corner_gain,speed_gain"
	header += ",world_x_m,world_z_m,road_wetness"
	for corner in ["fl", "fr", "rl", "rr"]:
		for metric in ["surface", "fx_n", "fy_n", "limit_n", "motor_nm", "brake_nm"]:
			header += "," + corner + "_" + metric
	header += ",engine_axle_nm,launch_axle_nm,esc_axle_nm,tcs_axle_nm"
	for corner in ["fl","fr","rl","rr"]:
		for metric in ["diff_nm","driver_brake_nm","tcs_brake_nm","esc_brake_nm","available"]:
			header += "," + corner + "_" + metric
	if "tuning" in _lab: header += _lab.tuning.csv_header()
	if not _file.store_line(header):
		_finish(true)
		return
	last_path = path
	sample_count = 0
	recording = true
	_remaining = 0
	_elapsed = 0
	_refresh()

func _finish(failed := false) -> void:
	_file.flush()
	failed = failed or _file.get_error() != OK
	_file.close()
	_file = null
	recording = false
	if failed:
		_message("Ошибка записи CSV · проверьте место")
	else:
		_message("Сохранено · " + last_path)

func _exit_tree() -> void:
	if recording:
		_finish()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED and recording:
		_finish()

func _physics_process(delta: float) -> void:
	if _lab.menu.visible or not _lab.hud.visible:
		return
	if _remaining > 0:
		_remaining -= delta
		if _remaining <= 0:
			_refresh()
	_elapsed += delta
	if _elapsed < 1.0 / HZ:
		return
	_elapsed = fmod(_elapsed, 1.0 / HZ)
	if not _supported():
		if recording:
			_finish()
		return
	var car = _lab.car
	if level == 1 or recording:
		_values[0] = car.throttle * 100
		_values[1] = car.brake * 100
		_values[2] = car.handbrake * 100
		_values[3] = car.steer * 100
		_values[4] = -car.acceleration.z / 9.81
		_values[5] = car.acceleration.x / 9.81
		_values[6] = rad_to_deg(atan2(car.global_basis.x.y, car.global_basis.y.y))
	if level == 1:
		_update_graphs()
	if recording:
		_record(car)
	queue_redraw()

func _record(car: RigidBody3D) -> void:
	var local := car.global_basis.inverse() * car.linear_velocity
	var row := "%.3f,%s,%d,%.2f,%d,%d" % [sample_count / float(HZ), car.name,
		car.drive_mode, Vector2(local.x, local.z).length() * 3.6, roundi(car.rpm), car.gear]
	for value in _values:
		row += ",%.3f" % value
	row += ",%.3f,%.3f" % [rad_to_deg(car.steering), rad_to_deg(car.angular_velocity.dot(car.global_basis.y))]
	for wheel in car.wheels:
		row += ",%.2f,%.1f,%.2f,%.2f,%d" % [wheel.compression * 1000, wheel.load_n,
			wheel.slip * 100, rad_to_deg(wheel.slip_angle), int(wheel.grounded)]
	for wheel in car.wheels:
		row += ",%.2f,%.3f,%.4f,%.2f,%.3f" % [wheel.condition.temperature_c, wheel.condition.pressure_bar,
			wheel.condition.wear * 100, wheel.flex.aligning_nm, rad_to_deg(wheel.camber_rad)]
	row += ",%.3f,%.3f,%.3f,%.3f" % [rad_to_deg(car.steering_limit), rad_to_deg(car.counter_applied),
		rad_to_deg(car.wheels[0].angle), rad_to_deg(car.wheels[1].angle)]
	var w = car.wheels
	row += ",%.1f,%.1f,%.3f,%.1f,%.1f,%.1f,%.1f" % [car.mass, car.payload_kg,
		rad_to_deg(asin(clampf(-car.global_basis.z.y, -1, 1))), w[0].load_n + w[1].load_n,
		w[2].load_n + w[3].load_n, w[0].load_n + w[2].load_n, w[1].load_n + w[3].load_n]
	row += ",%.3f,%d,%.2f,%.2f,%d,%d,%d,%d,%.3f,%.3f" % [
		rad_to_deg(atan2(local.x, -local.z)), int(car.traction_control), car.esc_torque_cut * 100.0,
		w[2].axle_torque_nm + w[3].axle_torque_nm, int(car.tcs_enabled), int(car.stability_enabled),
		int(car.counter_enabled), int(car.speed_enabled), car._normal_corner_gain, car._normal_speed_gain]
	row += ",%.3f,%.3f,%.3f" % [car.global_position.x, car.global_position.z, car.road_wetness]
	for wheel in car.wheels:
		row += ",%s,%.1f,%.1f,%.1f,%.1f,%.1f" % [wheel.surface.validate_filename().replace(",", "_"),
			wheel.force.x, wheel.force.y, wheel.limit_n, wheel.axle_torque_nm, wheel.brake_request_nm]
	var trace: Vector4 = car.torque_trace
	row += ",%.2f,%.2f,%.2f,%.2f" % [trace.x, trace.y, trace.z, trace.w]
	for wheel in car.wheels:
		row += ",%.2f,%.2f,%.2f,%.2f,%.4f" % [wheel.diff_nm, wheel.driver_brake_nm,
				wheel.tcs_brake_nm, wheel.esc_brake_nm, wheel.contact.available]
	if "tuning" in _lab: row += _lab.tuning.csv_values()
	if not _file.store_line(row):
		_finish(true)
		return
	sample_count += 1
	if sample_count % HZ == 0:
		_file.flush()
	if sample_count >= LIMIT:
		_finish()

func _update_graphs() -> void:
	for i in CHANNELS.size():
		var points := _graphs[i]
		if points.size() == HISTORY:
			points.remove_at(0)
		for j in points.size():
			points[j].x -= 3
		var amplitude := 20 if i < 3 else 10
		var base := 57 + 29 * i if i < 3 else 47 + 29 * i
		points.append(Vector2(394, base - amplitude * clampf(_values[i] / RANGES[i], -1, 1)))

func _label(x: int, y: int, value: String, color := Color.WHITE, width := -1, px := 17) -> void:
	var align := HORIZONTAL_ALIGNMENT_RIGHT if width > 0 else HORIZONTAL_ALIGNMENT_LEFT
	draw_string(ThemeDB.fallback_font, Vector2(x, y), value, align, width, px, color)

func _draw() -> void:
	if not _lab or _lab.menu.visible:
		return
	var area := Rect2(Vector2.ZERO, size)
	if OS.has_feature("mobile"):
		var safe := get_screen_transform().affine_inverse() * Rect2(DisplayServer.get_display_safe_area())
		if area.intersects(safe):
			area = area.intersection(safe)
	var y := area.position.y + 160
	var bottom := area.end.y - 100
	var right := false
	var driver = _lab.driver
	if driver and driver.buttons.visible and driver.regions.size() >= 5:
		right = driver.left_handed
		bottom = driver.regions[0].position.y - 10
	var factor := minf(1, minf((bottom - y) / PANEL.y, (area.size.x - 48) / PANEL.x))
	if factor <= 0:
		return
	var x := area.end.x - 24 - PANEL.x * factor if right else area.position.x + 24
	draw_set_transform(Vector2(x, y), 0, Vector2.ONE * factor)
	var full := level > 0 and _supported()
	draw_style_box(_box, Rect2(0, 0, PANEL.x, PANEL.y if full else 38))
	if _remaining > 0:
		_label(15, 25, _notice, MINT, -1, 15)
	elif not _supported():
		_label(15, 25, "Телеметрия недоступна", MUTED)
	else:
		var title := ["Телеметрия", "Динамика", "Колёса"][level] as String
		var changed: bool = _lab.car.assist_choices.values().any(func(v): return v != 0)
		_label(15, 25, title + "   /   " + MODES[_lab.car.drive_mode] + (" *" if changed else ""), AMBER)
		if recording:
			var seconds := floori(sample_count / float(HZ))
			_label(250, 25, "● CSV  %02d:%02d" % [floori(seconds / 60.0), seconds % 60], RED, 148)
		else:
			_label(234, 25, "4 с   ·   15 Гц" if level == 1 else "Перед / зад", MUTED, 164, 15)
	if full:
		if level == 1:
			_draw_dynamics()
		else:
			_draw_wheels()
		_draw_assists()

func _draw_assists() -> void:
	draw_line(Vector2(15,244),Vector2(399,244),LINE)
	var keys: Array = Settings.CATEGORIES["Помощники"]
	for i in keys.size():
		var key: String = keys[i].trim_prefix("aid_")
		var amount: float = _lab.car.get_assist_strength(key)
		var marker := "−" if amount <= 0 else ("½" if amount < 1 else "+")
		var color := MUTED if amount <= 0 else (AMBER if amount < 1 else MINT)
		_label(10 + (i % 5) * 80, 265 + int(i >= 5) * 23, marker + Settings.AID_NAMES[i], color, -1, 13)

func _draw_dynamics() -> void:
	for i in CHANNELS.size():
		var y := 53 + i * 29
		_label(15, y, CHANNELS[i], MUTED)
		var fmt := "%.0f" if i < 4 else "%.2f"
		_label(120, y, (fmt % _values[i]) + UNITS[i], COLORS[i], 81)
		var baseline := y + 4 if i < 3 else y - 6
		draw_line(Vector2(217, baseline), Vector2(394, baseline), LINE)
		if _graphs[i].size() > 1:
			draw_polyline(_graphs[i], COLORS[i], 2)

func _draw_wheels() -> void:
	var car = _lab.car
	var reference: float = car.mass * 9.81 * 0.5
	for i in 4:
		var x := 52 + i * 89
		_label(x, 51, ["Ход, мм", "Нагр., кН", "Букс, %", "Увод, °"][i], MUTED, 79, 15)
		var wheel = car.wheels[i]
		var y := 80 + i * 44
		_label(15, y, CORNERS[i], Color.WHITE if wheel.grounded else RED)
		_bar(52, y, wheel.compression * 1000, car.spec.travel * 1000, SKY, true)
		_bar(141, y, wheel.load_n / 1000, reference / 1000, MINT, false)
		_bar(230, y, wheel.slip * 100, 100, AMBER, true)
		_bar(319, y, rad_to_deg(wheel.slip_angle), 45, AMBER, true)
	draw_line(Vector2(15, 145), Vector2(399, 145), LINE)

func _bar(x: int, y: int, value: float, limit: float, color: Color, signed_value: bool) -> void:
	_label(x, y, "%.1f" % value, color, 79)
	draw_rect(Rect2(x, y + 8, 79, 4), LINE)
	var start := x + 39 if signed_value else x
	var length := clampf(value / limit, -1, 1) * (39 if signed_value else 79)
	draw_rect(Rect2(start + minf(length, 0), y + 8, absf(length), 4), color)
	if signed_value:
		draw_rect(Rect2(start, y + 6, 1, 8), MUTED)
