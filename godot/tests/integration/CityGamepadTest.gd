extends SceneTree

var failed := 0
var ui: Control

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failed += 1

func press(button: int) -> void:
	var event := InputEventJoypadButton.new()
	event.device = ui.pad_id
	event.button_index = button
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)

func run() -> void:
	var host := preload("res://game/World.tscn").instantiate()
	root.add_child(host)
	for i in 60:
		await physics_frame
	ui = host.controls
	# Synthetic button events exercise the same viewport routing as a physical pad.
	ui.pad_id = 9
	press(JOY_BUTTON_START)
	check(paused and ui.menu_open and ui.menu_index == 0, "Start pauses")
	press(JOY_BUTTON_DPAD_DOWN)
	check(ui.menu_index == 1 and not host.graphics_panel.visible, "Navigation does not select")
	press(JOY_BUTTON_A)
	check(host.graphics_panel.visible and paused, "Graphics receives focus")
	var original: Dictionary = host.presentation.settings_snapshot().duplicate(true)
	press(JOY_BUTTON_A)
	press(JOY_BUTTON_DPAD_DOWN)
	check(not host.graphics_panel.options.is_empty() and host.presentation.settings_snapshot()==original, "Preset browsing does not apply")
	press(JOY_BUTTON_B)
	check(host.graphics_panel.visible and host.graphics_panel.options.is_empty() and host.presentation.settings_snapshot()==original, "Back cancels preset selection")
	press(JOY_BUTTON_B)
	check(not host.graphics_panel.visible and ui.menu_open and paused, "Back closes only graphics")
	press(JOY_BUTTON_B)
	check(not ui.menu_open and not paused, "Back resumes")
	if paused:
		ui.release_all()
	var session: Node = host.session
	var feet: Vector3 = session.floor_feet_at(session.car.to_global(Vector3(-2.2,0,1.1)),false)
	host.player.reset_to(feet)
	for i in 30:
		await physics_frame
	press(JOY_BUTTON_Y)
	for i in 450:
		await physics_frame
		if session.state=="drive": break
	check(session.state=="drive", "Y enters Sport")
	for i in 10:
		await physics_frame
	press(JOY_BUTTON_Y)
	for i in 200:
		await physics_frame
		if session.state=="foot": break
	check(session.state=="foot" and host.player.is_physics_processing(), "Y exits Sport")
	host.vehicle_audio.bind_vehicle(null)
	host.queue_free()
	var until := Time.get_ticks_msec()+350
	while Time.get_ticks_msec()<until:
		OS.delay_msec(8)
		await process_frame
	quit(failed)
