extends "res://tests/physics/maneuvers.gd"

func run() -> void:
	check(Engine.physics_ticks_per_second == HZ, "Expected 60 Hz")
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(500, 2, 500)
	shape.position.y = -1
	road.set_meta("surface", "dry")
	road.add_child(shape)
	root.add_child(road)
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	root.add_child(car)
	var sport := await measure(1)
	var drift := await measure(2)
	check(sport.demand > drift.demand + 0.15, "Sport throttle pickup")
	check(drift.turn_in > sport.turn_in * 1.1, "Drift steering rate")
	check(absf(drift.lock_deg - sport.lock_deg) < 0.001, "Drift steering lock")
	check(drift.rack > 0 and drift.rack < drift.lock_deg, "Drift adaptive steering at speed")
	check(absf(sport.stroke_mm - drift.stroke_mm) < 0.001, "Sport suspension travel under impulse")
	check(drift.peak > sport.peak + 2.0, "Drift breakaway")
	check(sport.assisted and not drift.assisted, "Slide intervention")
	print("Track mode failures ", failures)
	quit(1 if failures else 0)

func measure(mode: int) -> Dictionary:
	# Isolate spring and damper response from steering and lateral load.
	await start(0.0, mode)
	car.linear_velocity = Vector3.DOWN * 0.75
	var stroke_mm := 0.0
	for i in 20:
		await physics_frame
		stroke_mm = maxf(stroke_mm, car.wheels[0].compression * 1000.0)
	car.set_command(1, 0, 0, 0)
	await ticks(6)
	var turn_in := rad_to_deg(car.steering)
	await ticks(24)
	var lock_deg := rad_to_deg(car.steering)
	await start(18.0, mode)
	check(car.abs_enabled and car.tcs_enabled == (mode == 1) and car.stability_enabled == (mode == 1), "Track assists")
	car.set_command(0, 1, 0, 0)
	await ticks(6)
	var demand := car.engine_demand
	await start(16.0, mode)
	car.set_command(TURN, 0, 0, 0)
	await ticks(36)
	var rack := rad_to_deg(car.steering)
	var peak := 0.0
	var assisted := false
	for i in HZ:
		var pull := i < 15
		car.set_command(TURN if pull else 0.0, 0, 0, float(pull))
		await physics_frame
		peak = maxf(peak, absf(beta()))
		assisted = assisted or absf(car.correction) > 0.01 or absf(car.stability) > 0.01
	var result := {
		"demand": demand, "rack": rack, "turn_in": turn_in, "lock_deg": lock_deg,
		"stroke_mm": stroke_mm, "peak": peak, "assisted": assisted,
	}
	print("Mode ", mode, " ", result)
	return result
