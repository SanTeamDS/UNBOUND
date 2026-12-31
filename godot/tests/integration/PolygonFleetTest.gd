extends SceneTree
var failures := 0
func _initialize(): run.call_deferred()
func ticks(n: int):
	for i in n: await physics_frame
func check(ok:bool, title:String):
	print("PASS " if ok else "FAIL ",title)
	if not ok: failures+=1
func run():
	set_meta("resume_map",2)
	change_scene_to_file("res://game/World.tscn")
	await scene_changed
	var w = current_scene
	await ticks(60)
	var original = w.car
	for model in ["Hatch","Offroad","Sport","Hatch"]:
		var adapter = w.session.primary if model=="Sport" else w.gallery.parking.cars[model]
		check(adapter.has_seat(),model+" markers")
		w.player.reset_to(adapter.body.to_global(Vector3(1.6 if model=="Offroad" else -1.6,.1,0)))
		await ticks(20)
		check(w.hud.interaction.text.contains(model),model+" prompt")
		var key := InputEventKey.new()
		key.physical_keycode=w.control_profile.keys.interact
		key.pressed=true
		root.push_input(key,true)
		key.pressed=false
		root.push_input(key,true)
		for i in 420:
			await physics_frame
			if w.session.state=="drive": break
		await ticks(20)
		check(w.session.state=="drive" and w.car==adapter.body and not w.menu.visible and not w.remote,model+" drive on site "+w.session.state+" "+w.notice.text)
		check(w.session.vehicles.filter(func(a):return a.is_occupied()).size()==1,"single owner")
		if w.session.state!="drive":break
		var initial: Vector3 = w.car.position
		var pedal := InputEventKey.new()
		pedal.physical_keycode=KEY_UP
		pedal.keycode=KEY_UP
		pedal.pressed=true
		Input.parse_input_event(pedal)
		await ticks(55)
		pedal.pressed=false
		Input.parse_input_event(pedal)
		check(w.car.position.distance_to(initial)>.35, model+" moves under input")
		w.reset()
		await ticks(45)
		check(w.car.position.distance_to(initial)<.35,model+" reset to own bay")
		w.set_view(3)
		await ticks(5)
		w.set_view(0)
		w.interact()
		await ticks(190)
		check(w.session.state=="foot" and w.player.rig.visible and w.player.collision_mask==25,model+" exit")
	var button: Button = w.hud.interaction
	var tap := InputEventScreenTouch.new()
	tap.index = 3
	tap.position = button.get_global_transform_with_canvas() * (button.size*.5)
	tap.pressed = true
	root.push_input(tap,true)
	tap.pressed = false
	root.push_input(tap,true)
	await ticks(140)
	check(w.session.state=="drive" and w.car.spec.hatch and not w.menu.visible,"Touch boards Hatch")
	w.select_map(0)
	await ticks(30)
	check(w.car==original and w.session.state=="foot" and w.player.is_inside_tree(),"return city")
	w.vehicle_audio.bind_vehicle(null)
	# AudioServer playback stops asynchronously. Let _exit_tree clear streams
	# and the audio thread release its references before ending this SceneTree,
	# just as the map-switch/character integration tests do.
	w.queue_free()
	for i in 40:
		OS.delay_msec(9)
		await process_frame
	quit(int(failures!=0))

