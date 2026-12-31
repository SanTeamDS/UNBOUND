extends SceneTree
# Run with --headless --fixed-fps 60. Compare the same parked cars in ABBA
# order, keeping the driving world, suspension and all colliders loaded.
# Include the engine's body integration callback before physics_frame.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world = load("res://game/World.tscn").instantiate()
	root.add_child(world)
	var parking = world.parking
	var failed := false
	for i in 200:
		await physics_frame
	for asleep in [false,true,true,false]:
		parking.set_physics_process(asleep)
		for adapter in parking.cars.values():
			adapter.body.can_sleep = asleep
			if not asleep:
				adapter.body.sleeping = false
		for i in 150:
			await physics_frame
		var samples := PackedInt64Array()
		await process_frame
		for i in 480:
			var start := Time.get_ticks_usec()
			await process_frame
			samples.append(Time.get_ticks_usec()-start)
			for adapter in parking.cars.values():
				if adapter.body.sleeping != asleep:
					failed = true
		samples.sort()
		print("PARK_TICK sleep=",asleep," median_us=",samples[240]," p95_us=",samples[455])
	world.vehicle_audio.bind_vehicle(null)
	world.queue_free()
	await process_frame
	var deadline := Time.get_ticks_msec()+150
	while Time.get_ticks_msec() < deadline:
		OS.delay_msec(4)
		await process_frame
	quit(int(failed))
