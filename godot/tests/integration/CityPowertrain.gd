extends "res://tests/integration/CityHandling.gd"

# Headless, isolated settings, --fixed-fps 60 -- <output directory> <model 0..2> [dry].
# Check route validity here. Compare throttle, slip and angle in trace.csv.

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or Engine.physics_ticks_per_second != 60:
		quit(2)
		return
	model = int(args[1])
	out = FileAccess.open(args[0].path_join("trace.csv"), FileAccess.WRITE)
	if not out:
		quit(2)
		return
	out.store_line("mode,test,gas,t,speed,beta,rpm,demand,raw,start,axle,front,rear,clutch,gear,park,hit,depth,x,z,right,lomega,romega,ls,rs,diff,lf,rf,ln,rn,ly,ry,front_right,front_diff")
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
		quit(2)
		return
	dry = args.has("dry")
	world.menu._change(0 if dry else 3, "weather")
	world.restore_pool_level(0.0 if dry else 1.0)
	for mode in [2,3,1,0]:
		world.menu._change(mode,"drive")
		for test in ["cold","rev"]:
			await trial(mode,test,1.0)
		if mode == 2:
			for gas in [1.0,0.55]:
				await trial(mode,"switch",gas)
				await trial(mode,"arc",gas)
				await trial(mode,"long",gas)
	out.close()
	world.queue_free()
	await process_frame
	# Let asynchronous city workers finish even under accelerated fixed FPS.
	var until := Time.get_ticks_msec() + 350
	while Time.get_ticks_msec() < until:
		OS.delay_msec(8)
		await process_frame
	quit(int(failures > 0))

func trial(mode: int, test: String, gas: float) -> void:
	var c = world.car
	var launch := test in ["cold","rev"]
	var pos := Vector3(22,0.12,-20.3) if launch else Vector3(-8.5 if dry and model == 0 else -4.5,0.12,15)
	var pose := Transform3D(Basis(Vector3.UP, PI/2 + (0.0 if launch else 0.22)), pos)
	world.driver.held_mask = 0
	c.reset_vehicle(pose)
	c.max_contacts_reported = 8
	for i in 55:
		await physics_frame
	var sink: Callable = world.driver.command_sink
	world.driver.command_sink = func(turn, pedal, brake, hand):
		sink.call(turn, pedal * gas, brake, hand)
	if launch:
		world.driver.held_mask = 20 if test=="rev" else 0
		for i in 60:
			await physics_frame
	else:
		c.linear_velocity = -pose.basis.z * 9.0
		for w in c.wheels:
			w.omega = 9.0 / w.rest.y
	for t in (90 if launch else (152 if test in ["switch","long"] else 96)):
		var reverse_turn := test in ["switch","long"] and t>=60
		var pull := (t>=13 and t<(36 if test=="long" else 24)) or (reverse_turn and t>=92 and t<(115 if test=="long" else 103))
		world.driver.held_mask = 4 if launch else (4 | (1 if reverse_turn else 2) | (16 if pull else 0))
		await physics_frame
		var v: Vector3 = c.global_basis.inverse() * c.linear_velocity
		var w = c.wheels
		var a: Vector4 = c.torque_trace
		var depth := 0.0
		for wheel in w:
			depth = maxf(depth,wheel.depth_mm)
		if c.get_contact_count() > 0 or not is_equal_approx(c.throttle,gas) or c.drive_mode != mode or not is_equal_approx(c.road_wetness,0.0 if dry else 1.0) or not w.all(func(h):return h.grounded):
			failures += 1
		out.store_csv_line(PackedStringArray([mode, test, gas, t, v.length(),
			-rad_to_deg(atan2(v.x, -v.z)), c.rpm, c.engine_demand, a.x, a.y, a.w,
			w[0].slip, w[2].slip, c._clutch_contact, c.gear, c.brake_system.parking,
			c.get_contact_count(), depth, c.position.x, c.position.z, w[3].slip,
			w[2].omega, w[3].omega, w[2].longitudinal, w[3].longitudinal, w[2].diff_nm,
			w[2].force.x, w[3].force.x, w[2].limit_n, w[3].limit_n, w[2].force.y,
			w[3].force.y, w[1].slip, w[0].diff_nm]))
	world.driver.command_sink = sink
	out.flush()
	print(model, " ",test," ",mode," ", gas," failures ",failures)
