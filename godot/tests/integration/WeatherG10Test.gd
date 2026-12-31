extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failures += int(not ok)

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	for i in 30:
		await physics_frame
	var d = w.city.district
	var pools = d.water_map
	var rain = w.get_node("Rain")
	var center := Vector3(-12,0,13.5)
	w.menu.state.merge({"weather":0,"night":0,"city_detail":2,"weather_fx":2},true)
	w.menu._apply()
	check(pools.level == 0.0 and d.road_finish.next_pass == null, "Dry World")
	rain.prepare_effects()
	var batches := [rain._fall, rain._glass, rain._spray, rain._wipers]
	var prepared: AudioStream = rain._prepared_sound
	var prepared_shader: Shader = rain._fall.material_override.shader
	var rng_state: int = rain._rng.state
	rain.prepare_effects()
	check(batches == [rain._fall, rain._glass, rain._spray, rain._wipers] and
			rain._rng.state == rng_state, "Repeated preparation keeps batches and random sequence")
	check(not rain._fall.visible and not rain._glass.visible and not rain._spray.visible and
			not rain._sound.playing and rain._sound.stream == null, "Dry preparation has no rain or audio")
	check(prepared == rain._prepared_sound and (w.menu.state.road_volume == 0 or prepared != null),
			"Prepared rain clip reused without starting playback")
	w.menu.state.weather = 3
	w.menu._apply()
	check(rain._fall == batches[0] and rain._glass == batches[1] and rain._spray == batches[2] and
			rain._fall.multimesh.visible_instance_count == 6800, "Full rain reuses prepared effects")
	check(rain._fall.material_override.shader == prepared_shader, "No shader switch on first storm")
	check(w.car.road_wetness == 1.0 and pools.depth_mm(center,1.0) == 0.0, "Surface film precedes pools")
	w._dry_road(2.7)
	var low: float = pools.depth_mm(center,1.0)
	check(low > 3.0 and low < 5.0 and is_equal_approx(pools.level,pools.surface.get_shader_parameter("wet")), "Shared partial depth")
	if d.road_paint:
		for receiver in [d.road_finish,d.road_paint]:
			check(receiver.get_shader_parameter("basins") == pools.texture and
					receiver.get_shader_parameter("period") == pools.PERIOD and
					is_equal_approx(receiver.get_shader_parameter("pool_level"), pools.level), "Shared road film")
	check(d.cover.texture == rain._fall.material_override.get_shader_parameter("roofs") and
			d.cover.plaza.material == d.cover.plaza_tiles and d.cover.tiles == d.cover.paving[0].material_override, "Shared cover and paving")
	if DisplayServer.get_name() != "headless":
		var im: Image = d.cover.texture.get_image()
		check(im.get_pixel(368,437).r > 0.6 and im.get_pixel(368,416).r == 0.0, "Canopy and open pavement")
		check(im.get_pixel(315,310).r > 0.55, "Bus stop roof")
	check(d.close_materials.brick.get_shader_parameter("rain") == 1.0, "Facade runoff")
	w.menu.open()
	w.menu._change(0,"weather")
	w.menu._cancel()
	check(is_equal_approx(pools.depth_mm(center,1.0),low), "Cancel restores pool level")
	if d.road_paint:
		check(is_equal_approx(d.road_finish.get_shader_parameter("pool_level"),pools.level) and
				is_equal_approx(d.road_paint.get_shader_parameter("pool_level"),pools.level), "Cancel restores road film")
	w.menu.state.weather = 1
	w.menu._apply()
	w._dry_road(15.0)
	check(pools.depth_mm(center,w.road_water) < low and pools.level > 0.0, "Partial pool evaporates")
	w.menu.state.merge({"weather":3,"weather_fx":0},true)
	w.menu._apply()
	for i in 10:
		w._dry_road(1.0)
	check(pools.depth_mm(center,1.0)>14.0, "Full depth independent of effects")
	w.menu.state.weather_fx = 2
	w.menu._apply()
	w.interact()
	for i in 240:
		await process_frame
		if w.session.state == "drive":
			break
	w.car.global_position = Vector3(-21,0.22,13.4)
	w.car.reset_physics_interpolation()
	for i in 32:
		await physics_frame
	var wake := false
	var plume := false
	for i in 65:
		w.car.linear_velocity = Vector3(10,w.car.linear_velocity.y,0)
		await physics_frame
		wake = wake or pools._remaining > 0.0
		plume = plume or (rain._spray.visible and rain._spray.material_override.get_shader_parameter("plume"))
	check(wake and pools.surface.get_shader_parameter("wake_active"), "Sport creates wakes in deep water")
	var bounds: Vector4 = pools.surface.get_shader_parameter("wake_bounds")
	var covered := 0
	for impulse in pools._wakes:
		if impulse.w > 0.0:
			covered += 1
			check(bounds.x <= impulse.x - 1.8 and bounds.z >= impulse.x + 1.8 and
					bounds.y <= impulse.y - 1.8 and bounds.w >= impulse.y + 1.8,
					"Wake bounds cover full shader radius")
	check(covered > 0, "Wake buffer contains active wheel contacts")
	check(plume, "City wheel mist")
	w.car.global_position.y += 15.0
	for i in 52:
		await physics_frame
	check(not pools.surface.get_shader_parameter("wake_active"), "Wakes decay after wheels leave water")
	w.menu.state.weather = 0
	w.menu._apply()
	check(pools.level == 0.0 and d.cover.plaza.material == d.cover.dry_plaza and not rain._spray.visible, "Dry reset")
	w.select_map(1)
	check(rain._cover == null, "Empty map releases cover")
	var clip: WeakRef = weakref(prepared) if prepared else null
	prepared = null
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	# Dummy audio runs on wall time even when fixed FPS advances the scene
	# faster. Let the mixer retire stopped vehicle and rain playbacks.
	var deadline := Time.get_ticks_msec() + 150
	while Time.get_ticks_msec() < deadline:
		OS.delay_msec(4)
		await process_frame
	check(clip == null or clip.get_ref() == null, "Rain clip released after world teardown")
	print("G10 failures ",failures)
	quit(int(failures>0))
