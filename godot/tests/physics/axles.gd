extends "res://tests/physics/maneuvers.gd"

func run() -> void:
	var ground := CollisionShape3D.new()
	ground.shape = BoxShape3D.new()
	ground.shape.size = Vector3(100,2,2000)
	ground.position.y = -1
	road.set_meta("surface","dry")
	road.add_child(ground)
	root.add_child(road)
	for fraction in [1.0,0.0,0.45]:
		car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
		if fraction == 1.0:
			car.spec = preload("res://vehicles/unbound/core/Hatch.tres")
		root.add_child(car)
		car.spec.front_drive = fraction
		await start(0)
		car.set_command(0,1,0,0)
		var elapsed := 0
		var samples := 0
		for i in 1080:
			await physics_frame
			elapsed += 1
			var front := car.wheels[0].axle_torque_nm+car.wheels[1].axle_torque_nm
			var rear := car.wheels[2].axle_torque_nm+car.wheels[3].axle_torque_nm
			if front+rear > 10:
				check(absf(front/(front+rear)-fraction)<0.0001,"Torque split")
				samples += 1
			if -car.linear_velocity.z >= 100/3.6: break
		check(samples > 30 and elapsed < 1080,"Reach 100")
		var z := car.position.z
		car.set_command(0,0,1,0)
		for i in 360:
			await physics_frame
			if car.linear_velocity.length() < 0.15: break
		print("Front share ", fraction, " acceleration s ",elapsed/60.0," stop m ",z-car.position.z)
		check(z-car.position.z < 55 and car.linear_velocity.length() < 0.15,"Stop")
		car.queue_free()
		await physics_frame
	print("Axle failures ",failures)
	quit(1 if failures else 0)
