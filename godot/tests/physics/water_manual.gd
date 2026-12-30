extends "res://tests/physics/maneuvers.gd"

func run() -> void:
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = BoxShape3D.new()
	floor_shape.shape.size = Vector3(1000,2,1000)
	floor_shape.position.y = -1
	road.set_meta("surface","dry")
	road.add_child(floor_shape)
	root.add_child(road)
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	root.add_child(car)
	await start(0)
	car.set_manual(true)
	check(car.toggle_engine(), "Stop at rest")
	car.set_command(0,1,0,0)
	await ticks(60)
	check(car.rpm == 0 and car.linear_velocity.length() < 0.1 and car.gear == 0, "Off")
	car.set_command(0,0,0,0)
	check(car.toggle_engine(), "Start")
	await ticks(18)
	check(car.starter > 0 and not car.engine_running and car.rpm > 0, "Cranking")
	await ticks(40)
	check(car.engine_running and car.gear == 0 and car.rpm == 900, "Idle")
	car.set_command(0,1,0,0)
	await ticks(60)
	check(car.rpm >= 6000 and car.linear_velocity.length() < 0.1, "N decouples engine")
	car.set_command(0,0,0,0)
	await ticks(90)
	check(car.shift_manual(-1), "Select reverse")
	car.set_command(0,0.6,0,0)
	await ticks(70)
	check(car.linear_velocity.z > 1 and not car.braking, "Manual reverse on throttle")
	check(car.shift_manual(1) and car.shift_manual(1) and car.gear == 1, "Request first while rolling backward")
	await ticks(120)
	check(car.linear_velocity.z < -1.0, "Forward without pedal release")
	await start(0)
	car.set_command(0,1,0,0)
	await ticks(300)
	check(car.gear == 1 and car.rpm <= car.spec.redline and -car.linear_velocity.z > 12, "No automatic upshift")
	check(car.shift_manual(1) and car.shift_manual(1) and car.shift_manual(1) and car.gear == 4, "Rapid upshifts")
	check(car.shift_manual(-1) and car.shift_manual(-1) and car.gear == 2, "Retarget in one clutch cycle")
	await ticks(75)
	check(not car.shift_manual(-1) and car.gear == 2, "Overrev protection")
	check(not car.toggle_engine(), "No engine stop while moving")
	car.set_manual(false)
	var map := preload("res://lab/weather/WaterMap.gd").new()
	check(map.depth_mm(Vector3(1.35,0,-42),1) > 15 and map.depth_mm(Vector3(-0.85,0,-42),1) < 0.1, "Split water")
	check(map.depth_mm(Vector3(129.35,0,-42),0) == 0, "Dry map")
	car.water_map = map
	var slow := await cross_pool(10.0)
	var fast := await cross_pool(32.0)
	check(slow < 0.01 and fast > 0.6, "Speed dependent lift")
	var wheel = car.wheels[1]
	wheel.water_contact(1.0 / 60.0, 15.0, 8.0, 230.0)
	check(wheel.depth_mm > 0 and wheel.hydro_critical_speed_mps > 0, "Loaded wet patch")
	wheel.road_wetness = 0.0
	wheel.water_contact(1.0 / 60.0, 15.0, 8.0, 230.0)
	check(wheel.depth_mm == 0 and wheel.hydro_critical_speed_mps == 0 and wheel.hydro == 0, "Dry patch clears water state")
	print("Water and manual failures ",failures)
	quit(1 if failures else 0)

func cross_pool(speed: float) -> float:
	# Coast in neutral to isolate water drag from engine braking.
	car.set_manual(true)
	await start(0.0,0,1.0)
	car.shift_manual(-1)
	car.linear_velocity = Vector3.FORWARD * speed
	for wheel in car.wheels:
		wheel.omega = speed / wheel.rest.y
	var peak := 0.0
	var drag := 0.0
	var yaw := 0.0
	var left := 0.0
	for i in 600:
		await physics_frame
		peak = maxf(peak, car.wheels[1].hydro)
		drag = maxf(drag, car.wheels[1].water_drag.length())
		left = maxf(left, car.wheels[0].depth_mm)
		yaw = maxf(yaw,absf(car.angular_velocity.y))
		if car.position.z < -62: break
	print("Pool ",speed," m/s lift ",peak," drag N ",drag," yaw ",yaw," left mm ",left," exit ",car.hydro)
	check(drag > 30 and left < 1 and yaw > 0.0001, "Asymmetric water force")
	check(car.hydro < 0.12 and car.position.z < -62, "Grip recovery")
	return peak
