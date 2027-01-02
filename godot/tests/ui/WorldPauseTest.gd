extends SceneTree

var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(value: bool, label: String) -> void:
	print("PASS " if value else "FAIL ", label)
	if not value:
		failures += 1

func _run() -> void:
	var world := preload("res://game/World.tscn").instantiate()
	root.add_child(world)
	current_scene = world
	for i in 45:
		await physics_frame
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc)
	esc.pressed = false
	root.push_input(esc)
	await process_frame
	_check(paused and world.modal and world.pause_panel.visible, "Pause overlay owns the modal state")
	_check(world.pause_panel._resume_button.has_focus(), "Pause focuses Continue")
	world._resume()
	await process_frame
	_check(not paused and not world.modal and not world.pause_panel.visible, "Continue restores gameplay")
	world.open_pause()
	await process_frame
	world._pause_maps()
	await process_frame
	_check(world.radial.visible and world.pause_panel.visible == false and paused, "Map menu opens while gameplay stays paused")
	world.radial.back()
	await process_frame
	_check(world.pause_panel.visible and paused, "Back from map menu restores pause")
	world._resume()
	world.vehicle_audio.bind_vehicle(null)
	world.queue_free()
	var deadline := Time.get_ticks_msec()+120
	while Time.get_ticks_msec()<deadline:
		OS.delay_msec(4)
		await process_frame
	quit(0 if failures == 0 else 1)
