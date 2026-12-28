extends SceneTree

class Lab extends Node:
	var car := preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	var menu := Control.new()
	var hud := Control.new()
	var driver: Node

func _initialize() -> void:
	# Assertions interrupt the coroutine before quit(). Fail CI in that case.
	create_timer(1).timeout.connect(func(): quit(1))
	_run.call_deferred()

func _run() -> void:
	var lab := Lab.new()
	root.add_child(lab)
	lab.car.freeze = true
	lab.add_child(lab.car)
	lab.add_child(lab.menu)
	lab.add_child(lab.hud)
	lab.menu.hide()
	var panel := preload("res://lab/telemetry/Telemetry.gd").new()
	lab.add_child(panel)
	panel.bind(lab)
	assert(not panel.is_physics_processing() and not panel.visible)
	assert(panel.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	panel.set_level(1)
	lab.car.set_drive_mode(3)
	lab.car.set_command(-0.2, 0.4, 0.0, 0.1)
	lab.car.steering = deg_to_rad(15)
	lab.car.acceleration = Vector3(4.905, 0, -9.81)
	lab.car.wheels[0].compression = 0.022
	lab.car.wheels[3].slip = -0.75
	lab.car.wheels[0].surface = "dry"
	lab.car.wheels[0].force = Vector2(123, -456)
	lab.car.wheels[3].brake_request_nm = 65.0
	panel.toggle_recording()
	assert(panel.recording, "Godot needs write access to user://telemetry")
	for tick in 300:
		panel._physics_process(1.0 / 60)
	assert(panel.sample_count == 75)
	assert(panel._graphs[0].size() == panel.HISTORY)
	lab.menu.show()
	panel._physics_process(1)
	assert(panel.sample_count == 75)
	lab.menu.hide()
	await process_frame
	await process_frame
	panel.set_level(2)
	await process_frame
	await process_frame
	panel.set_level(0)
	assert(panel.visible and panel.recording)
	for tick in panel.LIMIT:
		panel._physics_process(1.0 / 15)
	assert(not panel.recording and panel.sample_count == panel.LIMIT)
	var file := FileAccess.open(panel.last_path, FileAccess.READ)
	var header := file.get_csv_line()
	var row := file.get_csv_line()
	assert(header.size() == 127 and row.size() == header.size())
	assert(row[header.find("tcs_enabled")] == "1" and row[header.find("esc_cut_pct")].to_float() == 0)
	assert(row[header.find("fl_surface")] == "dry" and row[header.find("fl_fy_n")].to_float() == -456)
	assert(row[header.find("rr_brake_nm")].to_float() == 65)
	assert(row[header.find("steering_deg")].to_float() == 15)
	assert(row[header.find("fl_temp_c")].to_float() >= 20)
	assert(row[2] == "3" and row[6].to_float() == 40)
	assert(row[10].to_float() == 1 and row[11].to_float() == 0.5)
	assert(row[header.find("fl_travel_mm")].to_float() == 22)
	assert(row[header.find("rr_slip_pct")].to_float() == -75)
	for i in panel.LIMIT - 1:
		row = file.get_csv_line()
	assert(row[0] == "299.933")
	file.close()
	var previous := panel.last_path
	panel.toggle_recording()
	assert(panel.last_path != previous)
	panel.toggle_recording()
	DirAccess.remove_absolute(previous)
	DirAccess.remove_absolute(panel.last_path)
	print("Telemetry PASS")
	quit()
