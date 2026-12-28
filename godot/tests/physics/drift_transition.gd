extends "res://tests/physics/maneuvers.gd"

func run() -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1000, 2, 1000)
	shape.position.y = -1
	road.set_meta("surface", "dry")
	road.add_child(shape)
	root.add_child(road)
	for model in ["VehicleSpec", "Hatch", "Offroad"]:
		car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
		car.spec = load("res://vehicles/unbound/core/%s.tres" % model)
		root.add_child(car)
		for loaded in [false,true]:
			if loaded: car.set_payload(3,300)
			for direction in [-1,1]:
				await transition(model,direction)
		car.free()
	print("Transition failures ", failures)
	quit(1 if failures else 0)

func transition(model: String, direction: int) -> void:
	await start(18.0,2)
	var peak := 0.0
	var opposite := 0.0
	var switches := 0
	var last := 0
	for i in 300:
		var turn := 0.65 if i < 30 else (-0.85 if i < 86 else (0.65 if i < 105 else 0.0))
		var pull := (i >= 16 and i < 26) or (i >= 71 and i < 83)
		car.set_command(turn * direction, 0.22 if i < 130 and not pull else 0.0,0,float(pull))
		await physics_frame
		var slip := -beta() * direction
		peak = maxf(peak, slip)
		opposite = maxf(opposite, -slip)
		if absf(slip) > 4:
			if last != 0 and last != signf(slip): switches += 1
			last = int(signf(slip))
	print(model," ",car.mass," ",direction," swings %.2f / %.2f changes %d exit %.2f beta %.2f" % [peak,opposite,switches,car.linear_velocity.length(),beta()])
	check(peak > 5 and opposite > 5 and maxf(peak,opposite) < 40,model+" slide range")
	check(switches == 1 and absf(beta()) < 1 and absf(car.angular_velocity.y) < 0.05,model+" controlled transition")
	check(car.linear_velocity.length() > 8,model+" exit speed")
