extends SceneTree

# Run with isolated user settings, --fixed-fps 60 and -- <output directory> [capture [model]].
const Lab := preload("res://lab/DrivingLab.tscn")
var output: FileAccess
var folder: String
var capture := false
var counter := false
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or Engine.physics_ticks_per_second != 60:
		quit(2)
		return
	folder = args[0]
	capture = args.has("capture")
	counter = args.has("counter")
	output = FileAccess.open(folder.path_join("pools.csv"), FileAccess.WRITE)
	if not output:
		quit(2)
		return
	output.store_line("model,pool,side,speed,tick,x,z,kmh,beta,yaw,steer,gas,hand,depth,hydro,grip,slip")
	var selected := int(args[2]) if args.size() > 2 else 0
	for model in ([selected] if capture else [0, 1, 2]):
		var lab = Lab.instantiate()
		lab.hatch = model == 1
		lab.offroad = model == 2
		root.add_child(lab)
		current_scene = lab
		lab.menu._change(2, "drive")
		lab.menu._change(3, "weather")
		lab.vehicle_audio.process_mode = Node.PROCESS_MODE_DISABLED
		lab.driver.force_touch = true
		lab.driver.set_enabled(true)
		for i in 45:
			await physics_frame
		if lab.vehicle_id != model or lab.car.drive_mode != 2 or not lab.car.drift_enabled or lab.car.water_map == null:
			push_error("Wrong vehicle, mode or water map")
			quit(2)
			return
		var basins = lab.car.water_map
		for speed in ([27] if capture else [21, 27, 32]):
			for pool in (["wide"] if capture else ["flat", "wide", "split"]):
				lab.car.water_map = null if pool == "flat" else basins
				for side in ([1] if capture else [1, -1]):
					await drive(lab, speed, pool, side)
		lab.driver.held_mask = 0
		current_scene = null
		lab.queue_free()
		await process_frame
		await process_frame
	output.flush()
	if output.get_error() != OK:
		failures += 1
	output.close()
	print("DrivingLab pools failures ", failures)
	quit(int(failures > 0))

func drive(lab, speed: int, pool: String, side: int) -> void:
	var car = lab.car
	var centre := -42.0 if pool == "split" else 44.0
	lab.driver.held_mask = 0
	car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3(-side * 1.5, 0.15, centre + speed)))
	for i in 75:
		await physics_frame
	car.linear_velocity = Vector3.FORWARD * speed
	car.gear = 3 if speed > 22 else 2
	for w in car.wheels:
		w.omega = speed / w.rest.y
	var peak := 0.0
	var peak_depth := 0.0
	var overlap := 0.0
	var reverse := 0.0
	var lift := 0.0
	var settled := true
	for i in 300:
		var turn := (2 if side == 1 else 1) if i < 36 else 0
		if counter and i >= 36 and i < 60:
			turn = 1 if side == 1 else 2
		lab.driver.held_mask = (4 if i < 90 else 0) | turn | (16 if i >= 18 and i < 27 else 0)
		await physics_frame
		var v: Vector3 = car.global_basis.inverse() * car.linear_velocity
		var beta := -side * rad_to_deg(atan2(v.x, -v.z))
		var yaw := -side * rad_to_deg(car.angular_velocity.y)
		if not is_finite(beta) or not is_finite(yaw) or (i >= 280 and (absf(beta) > 3 or absf(yaw) > 5)):
			settled = false
		reverse = maxf(reverse, -beta)
		lift = maxf(lift, car.hydro)
		var depth := 0.0
		var grip := 0.0
		for w in car.wheels:
			depth = maxf(depth, w.depth_mm)
			grip += w.limit_n
		peak = maxf(peak, absf(beta))
		peak_depth = maxf(peak_depth, depth)
		if depth > 8:
			overlap = maxf(overlap, absf(beta))
		output.store_csv_line(PackedStringArray([lab.vehicle_id, pool, side, speed, i, car.position.x, car.position.z,
			v.length()*3.6, beta, yaw, car.steer, car.throttle, car.handbrake,
			depth, car.hydro, grip, maxf(car.wheels[2].slip, car.wheels[3].slip)]))
		if capture and i in [31, 59, 85, 165]:
			if root.get_texture().get_image().save_png(folder.path_join("frame%d.png" % i)) != OK:
				failures += 1
	print(lab.vehicle_id, " ", pool, " ", side, " ", speed, " peak/depth/overlap %.2f %.2f %.2f" % [peak, peak_depth, overlap])
	var contact_ok := peak_depth == 0 and lift == 0 if pool == "flat" else peak_depth >= 10 and overlap >= 5 and lift > 0.1
	if not contact_ok or not settled or peak < 5 or peak > 50 or reverse > 16:
		push_error("model %d %s side %d speed %d contact %s settled %s peak %.2f reverse %.2f" % [
			lab.vehicle_id, pool, side, speed, contact_ok, settled, peak, reverse])
		failures += 1
