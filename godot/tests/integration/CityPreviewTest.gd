extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var preview := preload("res://game/CityPreview.tscn").instantiate()
	root.add_child(preview)
	var failed := false
	preview.menu.state.weather = 3
	preview.apply_weather()
	# The hidden lab surface must not allocate its separate wet-road maps.
	failed = preview.get_node("WetRoad").basins != null
	for city in [true, false, true]:
		for i in 65:
			await physics_frame
		var ok: bool = preview.in_city == city and preview.car.road_mask == (32 if city else 1)
		ok = ok and preview.car.water_map == (preview.city.district.water_map if city else preview.get_node("WetRoad").basins)
		var lab_road := preview.get_node("WetRoad")
		ok = ok and lab_road.is_processing() == (not city)
		if not city:
			ok = ok and lab_road.basins != null
		for wheel in preview.car.wheels:
			ok = ok and wheel.grounded
		print("City ", city, " ground and water ", ok, " ", preview.car.position)
		failed = failed or not ok
		if city and preview.car.position.x > 3.0:
			preview.car.reset_vehicle(Transform3D(Basis(Vector3.UP,-PI/2),Vector3(12,.12,11.25)))
			for i in 45:
				await physics_frame
			var depth := 0.0
			for wheel in preview.car.wheels:
				depth = maxf(depth, wheel.depth_mm)
			print("Puddle depth mm ", depth)
			failed = failed or depth <= 0.0
		preview.toggle_course()
	preview.vehicle_audio.bind_vehicle(null)
	preview.queue_free()
	var until := Time.get_ticks_msec() + 350
	while Time.get_ticks_msec() < until:
		OS.delay_msec(8)
		await process_frame
	quit(int(failed))
