extends "res://tests/migration/parkour_actual_airborne.gd"
## Reuse the real positive/negative R4 grip fixtures. Only the sound observer
## is advanced manually because these fixtures run without a World scene.
var mix: Node

func run() -> void:
	root.add_child(stage)
	mix = root.get_node("CityAudioFX")
	physics_frame.connect(observe)
	await locomotion()
	for height in [2.88, 3.45]:
		mix._clear_world()
		mix.counters.clear()
		var result := await scenario(height, 0., 0.)
		var expected := 1 if height < 3. else 0
		print("CONTACT ", height, " ", result, " ", mix.counters)
		check(int(result.caught) == expected, "actual grip decision")
		check(mix.counters.get("grip", 0) == expected, "one grip only when caught")
		check(mix.counters.get("clearance", 0) == expected, "pull over ledge")
		check(mix.counters.get("jump", 0) == 1, "one takeoff")
	physics_frame.disconnect(observe)
	mix._clear_world()
	stage.free()
	# Let the audio thread release stopped streams even under fixed FPS.
	var until := Time.get_ticks_msec() + 350
	while Time.get_ticks_msec() < until:
		OS.delay_msec(8)
		await process_frame
	print("CONTACT MIX ", checks-failures.size(), "/", checks)
	quit(failures.size())

func locomotion() -> void:
	var floor_node := box(Vector3(0,-.5,0), Vector3(80,1,80))
	var actor := PLAYER.new()
	stage.add_child(actor)
	actor.setup(RIG.new())
	await settle(30)
	mix.counters.clear()
	for material in ["wood","metal","ice","gravel","grass","water","earth","dry"]:
		floor_node.set_meta("surface", material)
		await settle(2)
		var expected: String = {"water":"wet","dry":"hard","earth":"soil"}.get(material,material)
		check(mix.floor_mat == expected, "surface " + material)
	check(mix.counters.get("step", 0)==0, "stationary silence")
	for pace in [.45, 1.]:
		actor.set_controls(Vector2(0,-pace),Vector2.ZERO,false,false,false,false,false,0)
		await settle(34)
		var before: int = mix.counters.get("step", 0)
		await settle(120)
		var steps: int = mix.counters.get("step", 0) - before
		print("GAIT ", actor.velocity.length(), " steps/2s ", steps)
		check(steps in ([3,4] if pace < .5 else [7,8]), "R4 cadence")
	actor.clear_controls()
	await settle(40)
	actor.reset_to(Vector3(0,5,0))
	await settle(115)
	check(mix.counters.get("brace",0)==1, "stationary heavy landing")
	actor.reset_to(Vector3(0,5,0))
	actor.set_controls(Vector2(0,-1),Vector2.ZERO,true,false,false,false,false,0)
	await settle(105)
	check(mix.counters.get("roll",0)==1, "running roll")
	actor.queue_free()
	floor_node.queue_free()
	await settle(2)

func settle(n: int) -> void:
	for i in n:
		await physics_frame
		# The mixer uses wall time even when gameplay runs at fixed FPS.
		if i % 3 == 0: OS.delay_msec(24)

func observe() -> void:
	mix.event_clock += 1./60.
	for child in stage.get_children():
		if child is CharacterBody3D:
			mix._walk(child, child.global_position, 1./60.)
