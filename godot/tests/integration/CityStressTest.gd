extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	change_scene_to_file("res://game/World.tscn")
	await scene_changed
	var world = current_scene
	world.open_maps()
	if not paused or world.radial.labels.back() != "Стресс-тест":
		quit(1)
		return
	world.radial.choose(world.MAPS.size())
	await scene_changed
	var test = current_scene
	for tick in 220: await physics_frame
	if paused or test.driver.enabled or test.pilot.distance < 1.0 or test.session.car.get_driver_owner() != test:
		quit(2)
		return
	test._leave()
	await scene_changed
	for tick in 10: await physics_frame
	var ok: bool = current_scene.player.camera.current and not current_scene._driving() and not paused
	print("STRESS_MENU ",ok)
	current_scene.queue_free()
	await process_frame
	# Dummy audio mixes in wall time even when fixed FPS advances simulation faster.
	var deadline := Time.get_ticks_msec() + 100
	while Time.get_ticks_msec() < deadline:
		await process_frame
	quit(0 if ok else 3)
