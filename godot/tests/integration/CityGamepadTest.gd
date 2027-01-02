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

func axis(index:JoyAxis, value:float) -> void:
	var e:=InputEventJoypadMotion.new()
	e.device=ui.pad_id
	e.axis=index
	e.axis_value=value
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func check_handoff(host:Node) -> void:
	var original:int=host.pad
	host.driver.select_pad(9)
	check(ui.pad_id==9 and ui.pad_blocked,"One gamepad selection on foot and in car")
	axis(JOY_AXIS_RIGHT_X,0.8)
	ui.sample_controls()
	check(ui.pad_blocked and ui.sample_controls().look_delta.is_zero_approx(),"Held camera stick waits for neutral")
	axis(JOY_AXIS_RIGHT_X,0.0)
	ui.sample_controls()
	var zone:float=host.driver.deadzone
	host.driver.deadzone=0.3
	axis(JOY_AXIS_LEFT_X,0.25)
	check(ui.sample_controls().move.is_zero_approx(),"Foot stick uses configured deadzone")
	axis(JOY_AXIS_LEFT_X,0.9)
	check(ui.sample_controls().move.x>0.8,"Foot stick moves after release")
	axis(JOY_AXIS_LEFT_X,0.0)
	host.driver.deadzone=zone
	ui.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	axis(JOY_AXIS_LEFT_X,0.0)
	ui.sample_controls()
	axis(JOY_AXIS_LEFT_X,1.0)
	press(JOY_BUTTON_A)
	var background:Dictionary = ui.sample_controls()
	check(background.move.is_zero_approx() and not background.jump_pressed,"Background input cannot move or jump")
	ui.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(ui.sample_controls().move.is_zero_approx(),"Held stick after focus return waits for release")
	axis(JOY_AXIS_LEFT_X,0.0)
	ui.sample_controls()
	press(JOY_BUTTON_A)
	host.driver.select_pad(-1)
	check(ui.pad_id==-1 and not ui.sample_controls().jump_pressed,"Disconnect clears pending foot input")
	host.driver.select_pad(original)

func run() -> void:
	var host := preload("res://game/World.tscn").instantiate()
	root.add_child(host)
	for i in 60:
		await physics_frame
	ui = host.controls
	check_handoff(host)
	# Synthetic button events exercise the same viewport routing as a physical pad.
	ui.pad_id = host.pad if host.pad>=0 else 9
	press(JOY_BUTTON_START)
	await process_frame
	check(paused and host.pause_panel.visible and not ui.menu_open, "Start opens pause")
	press(JOY_BUTTON_DPAD_DOWN)
	press(JOY_BUTTON_A)
	await process_frame
	check(paused and host.menu.visible, "D-pad and A open settings")
	var original: Dictionary = host.menu.state.duplicate(true)
	for key in host.menu.RT_PARENT.values():
		check(host.menu.controls.has(key) == host.presentation.supports_city_rt(), "City RT availability " + key)
	press(JOY_BUTTON_A)
	press(JOY_BUTTON_DPAD_DOWN)
	check(host.menu.picker.visible and host.menu.state==original, "Preset browsing does not apply")
	press(JOY_BUTTON_B)
	check(host.menu.visible and not host.menu.picker.visible and host.menu.preset.has_focus() and host.menu.state==original, "Back cancels preset selection and restores focus")
	press(JOY_BUTTON_LEFT_SHOULDER)
	press(JOY_BUTTON_A)
	press(JOY_BUTTON_DPAD_DOWN)
	press(JOY_BUTTON_A)
	press(JOY_BUTTON_B)
	check(paused and host.menu.confirmation.visible and host.menu.choices.size() == 2 and host.menu.choices[1].has_focus(), "City asks before losing sound changes")
	press(JOY_BUTTON_B)
	check(paused and not host.menu.confirmation.visible and host.menu.controls.engine_volume.has_focus() and host.menu.state!=original, "Back keeps city draft")
	press(JOY_BUTTON_B)
	press(JOY_BUTTON_DPAD_LEFT)
	check(host.menu.choices[0].has_focus(), "Left selects No")
	press(JOY_BUTTON_A)
	check(paused and host.pause_panel.visible and host.menu.state==original, "City discards only on explicit choice")
	press(JOY_BUTTON_B)
	check(not host.menu.visible and not paused, "Back resumes")
	if paused:host.menu._cancel()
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
