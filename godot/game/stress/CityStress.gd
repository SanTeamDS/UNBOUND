extends "res://game/World.gd"
## Deterministic driver commands at 60 Hz. Measure real render intervals, never simulation delta.
const STAGES := ["День · набережная", "Ночь · ливень", "Ливень · салон"]
var pilot := preload("CityPilot.gd").new()
var panel := preload("StressPanel.gd").new()
var samples := PackedFloat64Array()
var stage := 0
var finished := false
var warmup := 90
var elapsed := 0.0
var previous := 0
var refresh_at := 0
var automated := "--stress-qa" in OS.get_cmdline_user_args()
var capture_dir := OS.get_environment("UNBOUND_STRESS_CAPTURE") if automated else ""
var captured := false
var rows: Array[Dictionary] = []
var graphs := panel.graphs
var resources := preload("StressResources.gd").new()
var all_frames := PackedFloat64Array()
var slow_frames := PackedFloat64Array()
var tail_capacity := 32
var fastest_ms := INF
var total_ms := 0.0
var summary := {}

func _use_saved_vehicle() -> bool:
	return false

func _ready() -> void:
	super()
	resources.start()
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
	panel.resources = resources
	layer.add_child(panel)
	panel.retry.pressed.connect(func(): get_tree().change_scene_to_file("res://game/stress/CityStress.tscn"))
	panel.leave.pressed.connect(_leave)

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
		var ms := maxi(1, now-previous)*0.001
		samples.append(ms)
		all_frames.append(ms)
		fastest_ms = minf(fastest_ms, ms)
		# Keep a sorted tail so HUD refreshes never sort the entire drive.
		if all_frames.size() > tail_capacity * 1000:
			tail_capacity *= 2
			slow_frames = all_frames.duplicate()
			slow_frames.sort()
			slow_frames = slow_frames.slice(-tail_capacity)
		elif slow_frames.size() < tail_capacity or ms > slow_frames[0]:
			slow_frames.insert(slow_frames.bsearch(ms), ms)
			if slow_frames.size() > tail_capacity: slow_frames.remove_at(0)
		total_ms += ms
		graphs.add_frame(ms)
	previous = now
	if now >= refresh_at:
		refresh_at = now + 250000
		panel.progress = (stage+pilot.progress)/STAGES.size()
		panel.caption = "%d/3  %s  ·  %d км/ч  ·  %d м" % [stage+1,STAGES[stage],roundi(car.linear_velocity.length()*3.6),roundi(pilot.distance)]
		graphs.flush()
		resources.sample()
		_refresh_stats()

func _refresh_stats() -> void:
	panel.queue_redraw()
	if all_frames.is_empty(): return
	summary = Lap.extremes(slow_frames, all_frames.size(), fastest_ms)
	summary.fps = all_frames.size()*1000.0/total_ms
	panel.summary = summary

func _capture(index: int) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture_dir.path_join("lap%d.png" % (index+1)))

# Hand off a complete lap. No scene objects or live buffers are shared.
class Lap:
	static func extremes(ordered: PackedFloat64Array, count: int, fastest: float) -> Dictionary:
		var slow := ceili(count / 1000.0)
		var duration := 0.0
		for i in slow: duration += ordered[-1-i]
		return {"min_fps":1000.0/ordered[-1], "max_fps":1000.0/fastest,
				"low_0_1_fps":1000.0*slow/duration}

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
		row.merge(extremes(samples, count, samples[0]))
		samples = PackedFloat64Array()

var _pending_laps: Array[Lap] = []

func _record() -> void:
	if samples.is_empty(): return
	graphs.flush()
	graphs.boundaries.append(graphs.history.size())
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
		print("CITY_STAGE ",lap.index+1," frames=",row.frames," fps=",row.fps," p50=",row.p50_ms,
				" p95=",row.p95_ms," p99=",row.p99_ms," max=",row.max_ms," over_33=",row.over_33_ms," distance=",lap.distance)
	_pending_laps.clear()

func _exit_tree() -> void:
	resources.stop()
	_collect_laps()
	super()

func _finish(message: String) -> void:
	_collect_laps()
	finished = true
	graphs.flush()
	resources.sample()
	resources.stop()
	_refresh_stats()
	if remote:
		session.car.release_driver(self)
		remote = false
	panel.finish(message, rows)
	if rows.size() == STAGES.size() and DisplayServer.get_name() != "headless" and capture_dir.is_empty():
		var report := FileAccess.open("user://city-stress.json",FileAccess.WRITE)
		if report:
			report.store_string(JSON.stringify({"renderer":RenderingServer.get_current_rendering_method(),
					"size":str(get_viewport().size),"settings":menu.state,"laps":rows,
					"summary":summary,"peaks":resources.peaks,"ram_source":resources.memory_label,
					"gpu_source":resources.gpu_label,"memory_unit":"MiB","load_unit":"percent"}, "  "))
	print("CITY_END ",message)
	if automated:
		var tree := get_tree()
		var valid := rows.size() == 3 and pilot.distance > 420.0
		await tree.process_frame
		vehicle_audio.bind_vehicle(null)
		tree.process_frame.connect(tree.quit.bind(0 if valid else 1), CONNECT_ONE_SHOT)
		queue_free()
