extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failures += int(not ok)

func run() -> void:
	# Headless defaults to a square 64 px viewport, excluding both side mirrors.
	root.size = Vector2i(1280, 720)
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	for i in 30:
		await physics_frame
	var v = w.car
	var view = w.view
	var rain = w.get_node("Rain")
	w.menu._profile(5 if RenderingServer.get_current_rendering_method() == "forward_plus" else 2)
	w.menu.state.merge({"weather":0, "night":0, "finish":2, "dirt":1, "mirrors":2, "weather_fx":2}, true)
	w.menu._apply()
	w.interact()
	for i in 240:
		await process_frame
		if w.session.state == "drive":
			break
	check(w.session.state == "drive" and view.chassis == v, "Sport binds its own chassis")
	w.set_view(w.rig.CABIN)
	var initial: float = view._glass.roughness
	v.linear_velocity = -v.global_basis.z * 15.0
	for i in 40:
		await physics_frame
	check(view.paint.get_shader_parameter("vehicle_speed") > 5.0, "Speed reaches paint")
	var film: float = view._runtime_dirt
	check(film > 0.001 and view.paint.get_shader_parameter("dirt") > 1.0/3.0, "Grounded travel deposits film")
	check(view._glass.roughness > initial, "Dry glass responds to dirt")
	w.menu._apply()
	check(is_equal_approx(view._runtime_dirt, film), "Settings preserve film")
	w.menu.state.weather = 1
	w.menu._apply()
	view.update_contamination(2.0, 0.0, w.road_water)
	check(is_equal_approx(view._runtime_dirt, film), "Wet pavement alone cannot wash a parked car")
	w.menu.state.weather = 3
	w.menu._apply()
	for i in 12:
		await process_frame
	check(rain._spray != null and rain._spray.visible and rain._spray.multimesh.visible_instance_count > 0, "Wheel spray emitted")
	check(rain._glass != null and rain._glass.visible and rain._glass.material_override.get_shader_parameter("airflow") > 0.0, "Moving cabin receives rain and airflow")
	var side_wet := false
	for mirror in w.mirrors._mirrors:
		if mirror.side != 0 and mirror.face.visible:
			side_wet = mirror.glass.get_shader_parameter("rain") > 0.0
	check(side_wet, "Visible side mirror receives rain")
	check(view._runtime_dirt < film and view.paint.get_shader_parameter("wetness") > 0.0, "Rain rinses road film")
	view.update_contamination(90.0, 0.0, w.road_water)
	check(is_equal_approx(view._dirt, 1.0/3.0), "Wash preserves manual dirt")
	w.menu.state.weather = 0
	w.menu._apply()
	for i in 6:
		await process_frame
	check(view.paint.get_shader_parameter("wetness") == 0.0 and v.road_wetness == 0.0, "Dry reset")
	check(not rain._spray.visible and not rain._glass.visible, "Rain and spray hidden")
	v.global_position.y += 15.0
	for i in 5:
		await physics_frame
	var airborne: float = view._runtime_dirt
	view.update_contamination(1.0, 20.0, 0.0)
	check(is_equal_approx(view._runtime_dirt, airborne), "Airborne wheels deposit nothing")
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	# Fixed simulation frames can finish before the audio mixer releases stopped voices.
	var deadline := Time.get_ticks_msec() + 150
	while Time.get_ticks_msec() < deadline:
		OS.delay_msec(4)
		await process_frame
	print("G6 failures ", failures)
	quit(int(failures > 0))
