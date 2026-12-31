extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	w.vehicle_audio.bind_vehicle(null)
	for i in 12: await physics_frame
	var m = w.menu
	assert(m.controls.has("weather_cycle"))
	m._change(0,"weather")
	assert(m.state.weather_cycle == 0)
	m._change(1,"weather_cycle")
	var last := 0.0
	for second in 300:
		w._advance_weather_cycle(1.0)
		var rate: float = w.presentation.rain_rate
		assert(absf(rate-last) < 0.05)
		assert(is_equal_approx(rate,w.get_node("Rain")._rain))
		assert(is_equal_approx(rate,w.get_node("Night")._clouds))
		assert(is_equal_approx(w.road_water,w.car.road_wetness))
		last = rate
		if second == 74: assert(is_equal_approx(rate,0.48))
		if second == 124:
			assert(rate == 1.0 and w.road_water == 1.0)
			m.open()
			m._change(0,"weather")
			assert(w.road_water == 0.0 and m.state.weather_cycle == 0)
			m._cancel()
			assert(m.state.weather_cycle == 1 and w.current_rain() == 1.0 and w.road_water == 1.0)
		if second == 179: assert(rate == 0.0 and is_equal_approx(w.road_water,0.85))
	assert(w.road_water == 0.0 and last == 0.0)
	m._change(2,"weather")
	assert(m.state.weather_cycle == 0 and is_equal_approx(w.current_rain(),0.48))
	w.queue_free()
	await process_frame
	await process_frame
	print("PASS weather cycle, wetness, manual override and cancel")
	quit()
