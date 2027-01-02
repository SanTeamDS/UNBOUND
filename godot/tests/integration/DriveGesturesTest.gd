extends SceneTree
## Use a disposable user profile with default Sport and controls.
var w
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok: failures += 1

func ticks(count: int) -> void:
	for i in count: await physics_frame

func touch(index: int, point: Vector2, down: bool, cancel := false) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.position = point
	ev.pressed = down
	ev.canceled = cancel
	root.push_input(ev, true)

func center(btn: Button) -> Vector2:
	return btn.get_global_transform_with_canvas() * (btn.size * .5)

func interact_key(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_E
	event.keycode = KEY_E
	event.pressed = pressed
	root.push_input(event,true)

func board() -> void:
	w.controls.vehicle_edge = true
	for i in 550:
		await physics_frame
		if w.session.state == "drive": break
	await ticks(30)
	check(w.session.state == "drive", "Sport boarded")
	w.driver.force_touch = true
	w.driver._refresh()

func run() -> void:
	change_scene_to_file("res://game/World.tscn")
	await scene_changed
	w = current_scene
	await ticks(45)
	await board()
	w.menu.open()
	w.menu._change(1,"camera_model")
	check(w.rig.rc12 and not w.rc12_physics, "Independent camera")
	w.menu._cancel()
	check(not w.rig.rc12, "Cancel restores camera")
	w.set_camera_model(1)
	w.driver.force_touch = true
	w.driver._refresh()
	await ticks(25)
	var gas: Vector2 = w.driver.buttons.get_global_transform_with_canvas() * w.driver.regions[2].get_center()
	touch(1,gas,true)
	var look := root.get_visible_rect().size * .5
	touch(2,look,true)
	var drag := InputEventScreenDrag.new()
	drag.index = 2
	drag.position = gas
	drag.relative = Vector2(30,0)
	root.push_input(drag,true)
	check(w.driver.held_mask == 4 and w.finger == 2 and w.orbit.x < 0, "Pedal and free look stay independent")
	touch(2,gas,false)
	var view := center(w.hud.view_button)
	touch(2,view,true)
	touch(3,view,true)
	touch(3,view,false)
	touch(2,view,false)
	check(w.camera_mode == 1 and w.driver.held_mask == 4, "One view change under two touches")
	await ticks(95)
	var point := center(w.hud.interaction)
	touch(4,point,true)
	await ticks(20)
	check(w._exit_hold_active and w.hud.interaction.text.contains("Тормоз"), "Holding applies service brake")
	touch(4,point,false,true)
	check(not w._exit_hold_active and w.session.state=="drive", "Canceled hold stays in car")
	await ticks(28)
	touch(1,gas,false)
	check(w.car.linear_velocity.length()>2, "Rolling before tap")
	var saved: Vector3 = w.car.linear_velocity
	w.car.linear_velocity = Vector3.FORWARD*23
	w.interact()
	check(w.session.state=="drive", "Excess speed rejected")
	w.car.linear_velocity = saved
	interact_key(true)
	interact_key(false)
	check(w.session.moving_exit, "Configured key tap")
	var obstacle := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	obstacle.add_child(collider)
	obstacle.position = w.session.exit_floor()+Vector3.UP
	root.add_child(obstacle)
	await ticks(3)
	check(w.session.state=="drive" and w.session.car.is_occupied(), "New obstacle cancels exit")
	obstacle.queue_free()
	await ticks(5)
	touch(4,point,true)
	touch(4,point,false)
	check(w.session.moving_exit, "Tap starts checked departure")
	await ticks(12)
	check(w.session.state=="foot" and w.player.velocity.length()>1 and w.player.collision_mask==25, "Momentum and foot controls restored")
	check(w.session.car._unattended_coast and not w.session.car.is_occupied(), "Unoccupied Sport coasts")
	await ticks(50)
	check(not w.session.fade.visible and w.player.grounded, "Landed and view restored")
	w.select_map(2)
	await ticks(35)
	w.select_map(0)
	await ticks(45)
	await board()
	touch(1,gas,true)
	await ticks(75)
	interact_key(true)
	await ticks(21)
	check(w._exit_hold_active, "Keyboard hold")
	w.pause_game(true)
	w.pause_game(false)
	interact_key(false)
	check(not w._exit_hold_active and w.session.state=="drive", "Pause cancels hold")
	await ticks(10)
	touch(1,gas,true)
	await ticks(55)
	point = center(w.hud.interaction)
	touch(4,point,true)
	for i in 240:
		await physics_frame
		if w.session.state=="exit": break
	check(w.session.state=="exit" and not w.session.moving_exit and w.car.linear_velocity.length()<.24, "Hold stops before normal exit despite gas")
	touch(1,gas,false)
	touch(4,point,false)
	await ticks(180)
	check(w.session.state=="foot" and not w.session.car._unattended_coast, "Normal animated exit complete")
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	# Let the autoload detach its streams and the mixer finish before shutdown.
	var until := Time.get_ticks_msec() + 350
	while Time.get_ticks_msec() < until:
		OS.delay_msec(8)
		await process_frame
	quit(1 if failures else 0)
