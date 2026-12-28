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
		await measure(model)
		if car.spec.hatch:
			await lift_off()
		var empty := car.mass
		car.set_payload(3,300)
		check(car.mass > empty and car.payload_kg == car.mass-empty, model+" added mass")
		await measure(model)
		await loaded_modes(model)
		var loaded := car.mass
		car.set_payload(3,300)
		check(car.mass == loaded, model+" repeated load")
		car.set_payload(0,0)
		check(car.mass == empty and is_equal_approx(car.loaded_front_share,car.spec.front_share), model+" unload")
		car.free()
	print("Body transfer failures ", failures)
	quit(1 if failures else 0)

func front() -> float:
	return car.wheels[0].load_n + car.wheels[1].load_n

func measure(model: String) -> void:
	await start(0.0,0)
	var weight := car.mass * 9.81
	var resting := front() / weight
	var share := 0.5 - car.center_of_mass.z / car.spec.wheelbase
	check(absf(resting-share) < 0.01, model+" static balance")
	car.set_command(0,1,0,0)
	await ticks(36)
	var launch := front() / weight
	check(launch < resting-0.02, model+" rear transfer")
	await start(24.0,0)
	car.set_command(0,0,1,0)
	var pitch := 0.0
	for i in 30:
		await physics_frame
		pitch = maxf(pitch,absf(rad_to_deg(car.rotation.x)))
	var braking := front()/weight
	check(braking > resting+0.07 and pitch < 10,model+" brake transfer")
	car.set_command(0,0,0,0)
	await ticks(90)
	check(absf(car.rotation.x) < 0.025,model+" pitch recovery")
	await start(18.0,0)
	var peak := 0.0
	var transfer := 0.0
	for i in 120:
		car.set_command(0.8 if i<60 else -0.8,0.12,0,0)
		await physics_frame
		peak = maxf(peak,absf(rad_to_deg(car.rotation.z)))
		var left := (car.wheels[0].load_n + car.wheels[2].load_n)/weight
		if i == 50: transfer = left - 0.5
		if i == 115: check(left < 0.48,model+" reversed lateral transfer")
	car.set_command(0,0,0,0)
	await ticks(24)
	var residual := absf(rad_to_deg(car.rotation.z))
	await ticks(90)
	print(model," kg ",car.mass," front rest/launch/brake %.3f %.3f %.3f pitch %.3f roll %.3f residual400 %.3f shift %.3f" % [resting,launch,braking,pitch,peak,residual,transfer])
	check(transfer > 0.02 and peak < 12 and absf(car.rotation.z) < 0.01,model+" lateral recovery")

func lift_off() -> void:
	for direction in [-1,1]:
		await start(18.0,3)
		car.set_command(0.55 * direction,0.5,0,0)
		await ticks(55)
		var before := absf(car.angular_velocity.y)
		var load_before := front()
		var peak := before
		car.set_command(0.55 * direction,0,0,0)
		for i in 30:
			await physics_frame
			peak = maxf(peak, absf(car.angular_velocity.y))
		print("Hatch lift ",direction," yaw ",before," -> ",peak," load change ",front()-load_before)
		check(front() > load_before and peak > before and absf(beta()) < 15, "Hatch lift off")

func loaded_modes(model: String) -> void:
	for mode in 4:
		await start(0.0,mode)
		var total := 0.0
		for wheel in car.wheels:
			total += wheel.load_n
		check(absf(total-car.mass*9.81) < 0.01 * total,model+" supported weight")
		check(car.wheels[2].compression > car.wheels[0].compression,model+" loaded stance")
		await start(18.0,mode,1.0)
		var peak := 0.0
		var inside := INF
		for i in 180:
			var steer := 0.65 if i < 45 else (-0.65 if i < 90 else 0.0)
			car.set_command(steer,0.12 if i<90 else 0.0,float(i>=100),0)
			await physics_frame
			peak = maxf(peak, absf(rad_to_deg(car.rotation.z)))
			for wheel in car.wheels:
				inside = minf(inside,wheel.load_n)
		check(inside >= 0.0 and peak < 12.0 and car.linear_velocity.is_finite(),model+" loaded roll")
		check(car.linear_velocity.length() < 15 and absf(car.angular_velocity.y) < 0.15,model+" loaded recovery")
		print(model," loaded mode ",mode," roll %.2f minimum reaction %.1f N" % [peak,inside])
