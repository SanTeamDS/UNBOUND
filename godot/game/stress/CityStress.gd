extends "res://game/World.gd"
## Deterministic driver commands at 60 Hz. Measure real render intervals, never simulation delta.
const STAGES := ["День · набережная", "Ночь · ливень", "Ливень · салон"]
var pilot := preload("CityPilot.gd").new()
var status := Label.new()
var meter := ProgressBar.new()
var panel := PanelContainer.new()
var samples := PackedFloat64Array()
var results: Array[String] = []
var stage := 0
var finished := false
var warmup := 90
var elapsed := 0.0
var previous := 0
var refresh_at := 0
var automated := "--stress-qa" in OS.get_cmdline_user_args()
var capture_dir := OS.get_environment("UNBOUND_STRESS_CAPTURE") if automated else ""
var captured := false
var retry := Button.new()
var rows: Array[Dictionary] = []

func _use_saved_vehicle() -> bool:
	return false

func _ready() -> void:
	super()
	_build_overlay()
	driver.set_enabled(false)
	hud.hide()
	menu.stats.hide()
	car.set_manual(false)
	menu.state.manual = 0
	if not session.car.claim_driver(self):
		_finish("Не удалось передать управление")
		return
	remote = true
	_ownership("foot")
	driver.set_enabled(false)
	get_window().focus_entered.connect(_neutral)
	print("CITY_START ",RenderingServer.get_current_rendering_method()," ",get_viewport().size,
			" scale=",get_viewport().scaling_3d_scale," mirrors=",menu.state.mirrors," cap=",Engine.max_fps)
	_begin_stage()

func _neutral() -> void:
	if remote: _drive(0.0,0.0,0.0,0.0)

func _build_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	layer.add_child(panel)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("101923eb")
	style.border_color = Color("ff9c43")
	style.border_width_left = 4
	style.set_content_margin_all(14)
	style.set_corner_radius_all(7)
	panel.add_theme_stylebox_override("panel",style)
	panel.position = Vector2(24,24)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",8)
	panel.add_child(column)
	var title := Label.new()
	title.text = "RIVERSIDE   /   СТРЕСС-ТЕСТ"
	title.modulate = Color("ffb469")
	column.add_child(title)
	column.add_child(status)
	status.custom_minimum_size.x = 340
	status.text = "Прогрев…"
	column.add_child(meter)
	meter.show_percentage = false
	meter.custom_minimum_size.y = 6
	retry.text = "Повторить заезд"
	retry.custom_minimum_size.y = 46
	retry.pressed.connect(func(): get_tree().change_scene_to_file("res://game/stress/CityStress.tscn"))
	column.add_child(retry)
	retry.hide()
	var leave := Button.new()
	leave.text = "В игру" if OS.has_feature("mobile") else "В игру   ·   Esc"
	leave.custom_minimum_size.y = 46
	leave.pressed.connect(_leave)
	column.add_child(leave)

func _leave() -> void:
	get_tree().change_scene_to_file("res://game/World.tscn")

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_leave()

func _unhandled_input(_event: InputEvent) -> void:
	# Manual camera orbit and gear controls must not disturb a recorded lap.
	pass

func _begin_stage() -> void:
	captured = false
	menu.state.weather = 0 if stage == 0 else 3
	menu.state.night = 0 if stage == 0 else 1
	apply_weather()
	set_view(3 if stage == 2 else 0)
	elapsed = 0.0
	# Carry the last timestamp over the lap boundary. Weather and camera
	# setup belong to the incoming lap, even when they block its first frame.
	samples.clear()
	refresh_at = 0

func _physics_process(dt: float) -> void:
	if finished: return
	if warmup > 0:
		warmup -= 1
		return
	elapsed += dt
	pilot.step(self,dt)
	if not captured and not capture_dir.is_empty() and pilot.progress > 0.35:
		captured = true
		_capture(stage)
	if elapsed > 70.0 or car.position.y < -2:
		_finish("Маршрут прерван · круг %d" % (stage+1))
	elif pilot.laps > stage:
		_record()
		stage += 1
		if stage == STAGES.size():
			_finish("Готово · %d м" % roundi(pilot.distance))
		else:
			_begin_stage()

func _process(dt: float) -> void:
	if finished: return
	# Preserve the regular dashboard, lamp updates, water and camera path.
	_dry_road(dt)
	_refresh_dashboard(dt)
	_follow(dt)
	if warmup > 0: return
	var now := Time.get_ticks_usec()
	if previous > 0:
		samples.append((now-previous)*0.001)
	previous = now
	if now >= refresh_at:
		refresh_at = now + 250000
		meter.value = 100.0*(stage+pilot.progress)/STAGES.size()
		status.text = "%d/3   %s\n%d FPS   ·   %d км/ч   ·   %d м" % [stage+1,STAGES[stage],Engine.get_frames_per_second(),roundi(car.linear_velocity.length()*3.6),roundi(pilot.distance)]

func _capture(index: int) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture_dir.path_join("lap%d.png" % (index+1)))

# Hand off a complete lap. No scene objects or live buffers are shared.
class Lap:
	var samples: PackedFloat64Array
	var index: int
	var distance: float
	var task := -1
	var row: Dictionary

	func calculate() -> void:
		samples.sort()
		var count := samples.size()
		var total := 0.0
		for value in samples: total += value
		row = {"frames":count, "fps":count*1000.0/maxf(0.001,total),
				"p50_ms":samples[ceili(count*0.50)-1], "p95_ms":samples[ceili(count*0.95)-1],
				"p99_ms":samples[ceili(count*0.99)-1], "max_ms":samples[-1],
				"over_33_ms":count-samples.bsearch(1000.0/30.0,false)}
		samples = PackedFloat64Array()

var _pending_laps: Array[Lap] = []

func _record() -> void:
	if samples.is_empty(): return
	var lap := Lap.new()
	lap.samples = samples
	samples = PackedFloat64Array()
	lap.index = stage
	lap.distance = pilot.distance
	if stage + 1 == STAGES.size() or OS.get_processor_count() <= 2:
		# The final screen consumes the last row immediately.
		lap.calculate()
	else:
		lap.task = WorkerThreadPool.add_task(lap.calculate, false, "City lap statistics")
	_pending_laps.append(lap)

func _collect_laps() -> void:
	for lap in _pending_laps:
		if lap.task != -1:
			WorkerThreadPool.wait_for_task_completion(lap.task)
		var row := lap.row
		row.stage = STAGES[lap.index]
		rows.append(row)
		results.append("%d   %5.1f     %.1f  /  %.1f  /  %.1f" % [lap.index+1,row.fps,row.p50_ms,row.p95_ms,row.p99_ms])
		print("CITY_STAGE ",lap.index+1," frames=",row.frames," fps=",row.fps," p50=",row.p50_ms,
				" p95=",row.p95_ms," p99=",row.p99_ms," max=",row.max_ms," over_33=",row.over_33_ms," distance=",lap.distance)
	_pending_laps.clear()

func _exit_tree() -> void:
	_collect_laps()
	super()

func _finish(message: String) -> void:
	_collect_laps()
	finished = true
	if remote:
		session.car.release_driver(self)
		remote = false
	meter.hide()
	retry.show()
	if rows.size() == STAGES.size() and DisplayServer.get_name() != "headless" and capture_dir.is_empty():
		var report := FileAccess.open("user://city-stress.json",FileAccess.WRITE)
		if report:
			report.store_string(JSON.stringify({"renderer":RenderingServer.get_current_rendering_method(),
					"size":str(get_viewport().size),"settings":menu.state,"laps":rows}, "  "))
	status.text = message + "\nКруг · FPS · p50 / p95 / p99, мс\n" + "\n".join(results)
	print("CITY_END ",message)
	if automated:
		var tree := get_tree()
		var valid := results.size() == 3 and pilot.distance > 420.0
		await tree.process_frame
		vehicle_audio.bind_vehicle(null)
		queue_free()
		tree.quit(0 if valid else 1)
