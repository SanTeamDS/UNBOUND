extends "res://tests/physics/maneuvers.gd"

func run() -> void:
	var ground := CollisionShape3D.new()
	ground.shape = BoxShape3D.new()
	ground.shape.size = Vector3(200,2,2000)
	ground.position.y = -1
	road.set_meta("surface","dry")
	road.add_child(ground)
	root.add_child(road)
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	car.spec = preload("res://vehicles/unbound/core/Offroad.tres")
	root.add_child(car)
	await start(0)
	check(car.wheels.all(func(w): return w.grounded and absf(w.compression)<0.02), "Settled on four tires")
	check(absf(car.wheels[0].rest.z+1.365)<0.001 and car.spec.front_drive==0.45,"Offroad dimensions")
	car.set_command(0,1,0,0)
	var elapsed := 0
	var powered := 0
	while elapsed < 1000 and -car.linear_velocity.z < 100/3.6:
		await physics_frame
		elapsed += 1
		if car.wheels.all(func(w): return w.axle_torque_nm>10): powered += 1
	check(elapsed<1000 and powered>elapsed*0.75,"AWD launch")
	var z := car.position.z
	car.set_command(0,0,1,0)
	await ticks(300)
	print("Offroad 0-100 ",elapsed/60.0," s, 100-0 ",z-car.position.z," m, powered ticks ",powered)
	check(car.linear_velocity.length()<0.15 and z-car.position.z<60 and absf(car.position.x)<0.25,"Straight braking")
	await start(16)
	car.set_command(0.65,0.3,0,0)
	var roll := 0.0
	for i in 120:
		await physics_frame
		roll = maxf(roll,absf(car.rotation.z))
	print("Roll ",rad_to_deg(roll)," deg, yaw ",car.angular_velocity.y)
	check(roll<0.24 and absf(car.angular_velocity.y)>0.1,"Stable turn")
	print("Offroad failures ", failures)
	quit(1 if failures else 0)
