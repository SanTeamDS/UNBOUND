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
		for wet in [0.0, 1.0]:
			await start(18.5, 2, wet)
			car.set_command(0.55, 1, 0, 1)
			await ticks(30)
			var held := car.rpm
			check(held > car.spec.redline * 0.72, model + " free rev")
			# The differential can still transfer torque between the two hubs.
			for i in [0, 2]:
				check(is_zero_approx(car.wheels[i].axle_torque_nm + car.wheels[i+1].axle_torque_nm), model + " disconnected")
			car.set_command(-0.55, 1, 0, 0)
			await ticks(9)
			print(model, " wet ", wet, " rpm held/released ", held, " / ", car.rpm, " torque ", car.torque_trace.w, " slip ", car.wheels[2].slip)
			check(car.torque_trace.w > 0 and car.rpm > 1600, model + " reengagement")
			if car.spec.front_drive == 0:
				check(car.wheels[2].slip > 0, model + " driven tire spins up after lock")
			await start(0.0, 3, wet)
			car.set_command(0, 1, 1, 0)
			await ticks(180)
			var driven := 0 if car.spec.front_drive == 1 else 2
			print(model, " burnout ", car.rpm, " speed ", car.linear_velocity.length(), " spin ", car.wheels[driven].omega, " holding ", car.wheels[2-driven].omega)
			check(car.wheels[driven].omega > 10 and car.linear_velocity.length() < 0.1, model + " brake stand")
			car.set_command(0, 0, 1, 0)
			await ticks(45)
			check(car.gear == 1 and absf(car.wheels[driven].omega) < 1, model + " brake stops wheels")
			await start(0.0, 3, wet)
			car.set_command(0, 1, 0, 0)
			await ticks(30)
			var standing := -car.linear_velocity.z
			await start(0.0, 3, wet)
			car.set_command(0, 1, 0, 1)
			await ticks(60)
			check(car.rpm > 0.85 * car.spec.redline and car.linear_velocity.length() < 0.1, model + " stationary rev")
			car.set_command(0, 1, 0, 0)
			await ticks(30)
			check(-car.linear_velocity.z > standing, model + " pre-rev improves initial acceleration")
			await ticks(30)
			check(-car.linear_velocity.z > 2.0, model + " launch on handbrake release")
		car.queue_free()
		await ticks(2)
	quit(int(failures > 0))
