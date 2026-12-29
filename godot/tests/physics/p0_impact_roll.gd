extends "res://tests/physics/maneuvers.gd"

const OFFROAD_SCALE := Vector3(0.81, 0.81, 0.91)

func box(size: Vector3, pose: Transform3D) -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	shape.transform = pose
	road.add_child(shape)

func check_roof_box(label: String, size: Vector3, center: Vector3) -> void:
	var node := car.get_node_or_null(label) as CollisionShape3D
	var shape := node.shape as BoxShape3D if node else null
	check(shape != null and not node.disabled and shape.size.is_equal_approx(size * OFFROAD_SCALE)
			and node.transform.is_equal_approx(Transform3D(Basis.IDENTITY, center * OFFROAD_SCALE)), "Offroad " + label)

func run() -> void:
	check(Engine.physics_ticks_per_second == HZ, "Expected 60 Hz")
	road.collision_layer = 33
	road.set_meta("surface", "dry")
	box(Vector3(600,2,600), Transform3D(Basis.IDENTITY, Vector3.DOWN))
	root.add_child(road)
	for model in ["Sport","Hatch","Offroad"]:
		print(model)
		# Offroad at 84 km/h stays inverted at 15 degrees. At 16 and 17
		# it rolls through a four-wheel landing before settling on its side.
		var slopes := [15, 16, 17, 18] if model == "Offroad" else [17, 12]
		for slope in slopes:
			var tilt := Basis(Vector3.RIGHT, deg_to_rad(slope))
			box(Vector3(1,0.3,5), Transform3D(tilt, Vector3(1,0,-80) + tilt * Vector3(0,-0.15,-2.5)))
			car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
			if model != "Sport":
				car.spec = load("res://vehicles/unbound/core/"+model+".tres")
			car.collision_layer = 16
			car.road_mask = 32
			car.position.y = 0.15
			root.add_child(car)
			var expected_scale := OFFROAD_SCALE if model == "Offroad" else Vector3.ONE
			check(car.spec.model_scale.is_equal_approx(expected_scale), model + " model scale")
			if model == "Offroad":
				for i in 4:
					var hub := Vector3(-0.8181 if i % 2 == 0 else 0.8181, 0.4536, -1.365 if i < 2 else 1.365)
					check(car.wheels[i].rest.is_equal_approx(hub), "Offroad hub %d" % i)
				check(not car.has_node("RoofRack"), "Legacy solid roof rack")
				check_roof_box("Roof", Vector3(1.236, 0.038, 2.008), Vector3(0, 2.569, 0.847))
				check_roof_box("RackLeft", Vector3(0.19, 0.107, 1.94), Vector3(-0.61, 2.6415, 0.82))
				check_roof_box("RackRight", Vector3(0.19, 0.107, 1.94), Vector3(0.61, 2.6415, 0.82))
				check_roof_box("RackFront", Vector3(1.15, 0.101, 0.178), Vector3(0, 2.6865, -0.225))
			await ticks(90)
			await drive(model, slope)
			car.free()
			road.get_child(1).free()
			await physics_frame
	print("Impact roll failures ", failures)
	quit(1 if failures else 0)

# Start from rest. No pose, velocity, gear or wheel overrides in the run.
func drive(model: String, slope: int) -> void:
	var loss := -1
	var speed := 0.0
	var worst := 1.0
	var gear := 0
	var unsupported := 0
	var down := 0
	var residual := 0
	var rises := 0
	var ramp_hit := false
	var peak_roll := 0.0
	var shaft_start := 0.0
	var shaft_end := 0.0
	var rpm_start := 0.0
	var rpm_end := 0.0
	var span := 0
	var landed := -1
	var label := "%s-%d" % [model, slope]
	var folder := ProjectSettings.globalize_path("res://../build/p0-impact/").simplify_path()
	DirAccess.make_dir_recursive_absolute(folder)
	var log_file := FileAccess.open(folder + "/" + label + ".csv", FileAccess.WRITE)
	log_file.store_line("tick,z,y,up_y,roll_rate,speed_ms,contacts,front_n,rear_n,drive_support,throttle,drive,demand,gear,shaft_rad_s,rpm")
	for i in 650:
		var old_gear := car.gear
		var previous := absf(car._shaft_speed())
		car.set_command(0, float(loss < 0), 0, 0)
		await physics_frame
		var contacts := 0
		for wheel in car.wheels:
			contacts += int(wheel.grounded)
			if wheel.grounded and wheel.contact_point.y > 0.03:
				ramp_hit = true
		var front := car.wheels[0].load_n + car.wheels[1].load_n
		var rear := car.wheels[2].load_n + car.wheels[3].load_n
		var supported := (car._front_drive > 0 and front > 0) or (car._front_drive < 1 and rear > 0)
		var shaft := absf(car._shaft_speed())
		var up := car.global_basis.y.y
		var roll := car.angular_velocity.dot(car.global_basis.z)
		log_file.store_csv_line(PackedStringArray([i, car.position.z, car.position.y, up, roll,
				car.linear_velocity.length(), contacts, front, rear, supported, car.throttle,
				car.drive, car.engine_demand, car.gear, shaft, car.rpm]))
		if car.position.z > -77:
			speed = car.linear_velocity.length()
			continue
		worst = minf(worst, up)
		peak_roll = maxf(peak_roll, absf(roll))
		if not supported:
			unsupported += 1
			down += int(car.gear < old_gear)
			if loss >= 0:
				residual += int(car.throttle > 0 or car.drive > 0 or car.engine_demand > 0.00001)
				rises += int(shaft > previous + 0.0001)
		if contacts == 0 and loss < 0:
			loss = i
			check(car.throttle > 0.99 and ramp_hit, label + " expected powered takeoff")
			gear = car.gear
			shaft_start = shaft
			rpm_start = car.rpm
		if loss >= 0 and i == loss + span and contacts == 0:
			span += 1
			shaft_end = shaft
			rpm_end = car.rpm
		if loss >= 0 and contacts == 4 and landed < 0:
			landed = i
	log_file.close()
	print("%s km/h %.2f ramp %s minUp %.4f finalUp %.4f loss %d gear %d span %d landing %d" % [
		label, speed * 3.6, ramp_hit, worst, car.global_basis.y.y, loss, gear, span, landed])
	print("shaft %.3f -> %.3f rpm %.1f -> %.1f unsupported %d down %d residual %d rises %d" % [
		shaft_start, shaft_end, rpm_start, rpm_end, unsupported, down, residual, rises])
	check(speed > 20 and peak_roll > 2.0 and ramp_hit and worst < -0.85, label + " no inversion")
	var expect_return := slope == (18 if model == "Offroad" else 17)
	if expect_return:
		check(landed > loss and car.global_basis.y.y > 0.95, label + " no recovery")
	else:
		if model == "Offroad" and slope in [16, 17]:
			check(landed > loss, label + " missing intermediate landing")
			check(absf(car.global_basis.y.y) < 0.1, label + " not on side at end")
		else:
			check(landed < 0 and car.global_basis.y.y < -0.8, label + " not inverted at end")
	check(not car.manual and gear >= 2 and span >= HZ, label + " insufficient free rotation")
	check(down == 0 and residual == 0 and rises == 0, label + " unsupported driveline")
	check(shaft_start > shaft_end and rpm_start > rpm_end, label + " no decay")
