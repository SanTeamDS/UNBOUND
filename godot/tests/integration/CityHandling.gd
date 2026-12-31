extends SceneTree

# Use a clean settings directory, --fixed-fps 60 -- <output directory> <model 0..2>.
var world
var out: FileAccess
var model: int
var failures := 0
var dry := false
var capture := ""

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or Engine.physics_ticks_per_second != 60:
		quit(2)
		return
	model = int(args[1])
	dry = args.has("dry")
	if args.has("capture"):
		capture = args[0]
	out = FileAccess.open(args[0].path_join("city.csv"), FileAccess.WRITE)
	if not out:
		quit(2)
		return
	out.store_line("model,mode,scenario,speed,tick,x,z,kmh,beta,yaw,heading,rack,cmd,gas,demand,front,rear,depth,hydro,hits,ground,gear")
	world = load("res://game/World.tscn").instantiate()
	world.hatch = model == 1
	world.offroad = model == 2
	root.add_child(world)
	current_scene = world
	world.vehicle_audio.process_mode = Node.PROCESS_MODE_DISABLED
	world.driver.force_touch = true
	for i in 100:
		await physics_frame
	world.interact()
	for i in 400:
		await physics_frame
		if world._driving():
			break
	if not world._driving() or world.vehicle_id != model or not world.in_city:
		push_error("No city driver " + world.session.state)
		quit(2)
		return
	world.menu._change(0 if dry else 3, "weather")
	world.restore_pool_level(0.0 if dry else 1.0)
	for mode in [3, 1, 2]:
		world.menu._change(mode, "drive")
		if mode == 2 and args.has("soft"):
			world.menu._change(3, "aid_counter")
			world.menu._change(3, "aid_drift")
			if world.car.get_assist_strength("counter") != 0.5 or world.car.get_assist_strength("drift") != 0.5:
				push_error("Soft assists were not applied")
				failures += 1
		if not capture.is_empty():
			await drive(mode, "hand" if mode == 2 else "pool", 7 if mode == 2 else 24)
			continue
		if mode != 2:
			if not dry:
				for scenario in ["wet", "pool"]:
					await drive(mode, scenario, 24)
			for speed in [7, 10]:
				await drive(mode, "turn", speed)
		else:
			for speed in [7, 10]:
				for scenario in ["hold", "hand", "pull"]:
					await drive(mode, scenario, speed)
				if args.has("partial"):
					await drive(mode, "partial", speed)
	out.flush()
	if out.get_error() != OK:
		failures += 1
	out.close()
	world.queue_free()
	await process_frame
	var until := Time.get_ticks_msec() + 350
	while Time.get_ticks_msec() < until:
		OS.delay_msec(8)
		await process_frame
	print("City failures ", failures)
	quit(int(failures > 0))

func drive(mode: int, scenario: String, speed: int) -> void:
	var car = world.car
	var straight := scenario in ["wet", "pool"]
	var origin := Vector3(-10.5 if speed == 7 else -5.5, 0.12, 15)
	# A tighter dry arc needs a later turn-in to clear the inside building.
	if dry:
		origin.x = -13 if speed == 7 else -9
	if straight:
		origin = Vector3(22, 0.12, -20.3)
	var pose := Transform3D(Basis(Vector3.UP, PI/2), origin)
	world.driver.held_mask = 0
	car.water_map = null if scenario == "wet" else world.city.district.water_map
	car.reset_vehicle(pose)
	car.max_contacts_reported = 8
	car.contact_monitor = true
	var touched := false
	for i in 55:
		# A background capture window can lose focus during shader compilation.
		# Simulate the input device returning to the game while still neutral.
		if not capture.is_empty() and not world.driver.focused:
			world.driver._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
		await physics_frame
	car.linear_velocity = -pose.basis.z * speed
	car.gear = 3 if straight else 1
	for wheel in car.wheels:
		wheel.omega = speed / wheel.rest.y
	var heading := 0.0
	var peak := 0.0
	var lift := 0.0
	var deepest := 0.0
	var held := 0
	var input_seen := false
	var sink: Callable = world.driver.command_sink
	var pedal := 0.25 if scenario == "partial" else 1.0
	if scenario == "partial":
		# Keep the real steering filter and ownership checks. Simulate a
		# quarter trigger at the boundary between DriverInput and World.
		world.driver.command_sink = func(turn, gas, brake, hand):
			sink.call(turn, gas * pedal, brake, hand)
	var valid: bool = car.drive_mode == mode and is_equal_approx(car.road_wetness, 0.0 if dry else 1.0)
	for tick in (90 if straight else 120):
		var turn := (tick >= 30 and tick < 36) if straight else true
		var release := 24 if scenario == "hand" else (30 if scenario == "partial" else 33)
		var hand := scenario in ["hand", "pull", "partial"] and tick >= 15 and tick < release
		world.driver.held_mask = 4 | ((1 if straight else 2) if turn else 0) | (16 if hand else 0)
		await physics_frame
		if not touched and car.get_contact_count() > 0:
			touched = true
			print(tick, car.get_colliding_bodies())
		var v: Vector3 = car.global_basis.inverse() * car.linear_velocity
		var sign_turn := 1.0 if straight else -1.0
		var beta := sign_turn * rad_to_deg(atan2(v.x,-v.z))
		var yaw := sign_turn * rad_to_deg(car.angular_velocity.y)
		heading += yaw / 60.0
		var depth := 0.0
		var ground := 0
		for wheel in car.wheels:
			depth = maxf(depth, wheel.depth_mm)
			ground += int(wheel.grounded)
		var w = car.wheels
		input_seen = input_seen or absf(car.steer) > 0.1
		valid = valid and is_equal_approx(car.throttle, pedal)
		valid = valid and ground == 4 and v.is_finite() and is_finite(yaw)
		peak = maxf(peak, absf(beta))
		lift = maxf(lift, car.hydro)
		deepest = maxf(deepest, depth)
		held += int(beta >= 10 and beta <= 38)
		if not capture.is_empty() and tick == (35 if straight else 60):
			if root.get_texture().get_image().save_png(capture.path_join("mode%d.png" % mode)) != OK:
				failures += 1
		out.store_csv_line(PackedStringArray([model,mode,scenario,speed,tick,car.position.x,car.position.z,v.length()*3.6,beta,yaw,heading,
			rad_to_deg(car.steering),car.steer,car.throttle,car.engine_demand,rad_to_deg(w[0].slip_angle+w[1].slip_angle)/2,
			rad_to_deg(w[2].slip_angle+w[3].slip_angle)/2,depth,car.hydro,car.get_contact_count(),ground,car.gear]))
	world.driver.command_sink = sink
	print(model, " ", mode, " ", scenario, " ", speed, " wet ", car.road_wetness, " heading ", heading)
	if straight:
		valid = valid and peak < 5 and absf(car.position.z - origin.z) < 1 and car.position.x < -10
		valid = valid and (deepest >= 12 and lift > 0.3 if scenario == "pool" else deepest == 0 and lift == 0)
	else:
		valid = valid and heading > 50 and peak < (40 if mode == 2 else 12)
		if mode == 2 and model == 0:
			valid = valid and held >= 30
	if not valid or touched or not input_seen:
		failures += 1
		push_error("mode %d %s %d peak %.1f held %d depth %.1f contact %s" % [mode, scenario, speed, peak, held, deepest, touched])
	out.flush()
