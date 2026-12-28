extends SceneTree
# Same project with isolated temporary user://. Candidate is scoped to this process.
# Use -- --unbound-p3-counter-strength to exercise the new path.
const PATH := "res://vehicles/unbound/core/VehicleController.gd"
var staged: GDScript
# This loader changes only this test process's resource cache, before either
# entry scene loads. Runtime source on disk and the .git index remain unchanged.
func stage_for_process() -> bool:
	var original := FileAccess.get_file_as_string(PATH).replace("\r\n","\n")
	if original.sha256_text() != "82410d2c930025c91e0cc50226191e0fe746c0088761a5165768ff7c822458c6":
		push_error("Wrong baseline source")
		return false
	var patch_path: String = get_script().resource_path.get_base_dir().path_join("candidate.patch")
	var patch := FileAccess.get_file_as_string(patch_path).replace("\r\n","\n")
	if patch.sha256_text() != "030f62a3ec06c619b59acf54061a502c8190950945ba4563d510ff5c8a943f2c":
		push_error("Wrong or missing P3 candidate patch")
		return false
	var previous := ""
	var proposed := ""
	var hunk := false
	var result := original
	for line in (patch + "@@ end").split("\n"):
		if line.begins_with("@@"):
			if hunk:
				if result.count(previous) != 1:
					push_error("Ambiguous patch context")
					return false
				result = result.replace(previous,proposed)
			hunk = true
			previous = ""
			proposed = ""
		elif hunk and not line.is_empty():
			var body: String = line.substr(1) + "\n"
			if line[0] == " " or line[0] == "-": previous += body
			if line[0] == " " or line[0] == "+": proposed += body
	if result.sha256_text() != "e25902bedc941d15a27ba5444845648105b46deef4a5607502372acdf5c6c636":
		push_error("Unexpected patched source")
		return false
	staged = GDScript.new()
	staged.take_over_path(PATH)
	staged.source_code = result
	return staged.reload() == OK and staged.can_instantiate() and ResourceLoader.load(PATH) == staged

var failures: int = 0
var checks: int = 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func replay(menu, car, choice: int) -> Array[float]:
	var result: Array[float] = []
	# A live Off selection is also the public reset of previous intervention.
	menu.controls.aid_counter.item_selected.emit(1)
	check(is_zero_approx(car.correction), "Off clears residual immediately")
	menu.controls.aid_counter.item_selected.emit(choice)
	var gain: float = car.get_assist_strength("counter")
	check(is_equal_approx(gain, [1.0, 0.0, 1.0, 0.5][choice]), "persisted choice strength")
	# Input perturbations in radians; this is a control-law replay, NOT driving.
	for i in 84:
		var beta: float = 0.8 if i < 28 else (-0.8 if i < 56 else 0.0)
		car._steer(1.0 / 60.0, 25.0, tan(beta) * 25.0, 0.0, beta)
		result.append(float(car.correction))
	return result

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var user_path := ProjectSettings.globalize_path("user://").replace("\\","/").trim_suffix("/").to_lower()
	var isolated := OS.get_environment("UNBOUND_P3_PROFILE").replace("\\","/").trim_suffix("/").to_lower()
	if isolated.is_empty() or not user_path.begins_with(isolated + "/"):
		push_error("Expected isolated user://")
		quit(3)
		return
	if not stage_for_process():
		quit(2)
		return
	var lab_path := "res://lab/DrivingLab.tscn" if args.has("--p3-lab") else "res://game/World.tscn"
	var lab = load(lab_path).instantiate()
	lab.hatch = args.has("--p3-hatch")
	lab.offroad = args.has("--p3-offroad")
	root.add_child(lab)
	current_scene = lab
	await process_frame
	var car = lab.car
	if car.get_script() != staged or not ("p3_counter_strength" in car):
		push_error("Candidate patch not present. Refusing to report a native candidate test.")
		quit(2)
		return
	var menu = lab.menu
	lab.open_radial()
	lab.radial.choose(0)
	lab.radial.choose(4)
	await process_frame
	await process_frame
	check(paused and menu.visible and menu.controls.aid_abs.has_focus(), "real assists page")
	menu.controls.drive.item_selected.emit(0)
	menu._all_assists(1)
	# World starts parked; release the real parking command for the fixed input replay.
	car.set_command(0,0,0,0,false)
	var full := replay(menu, car, 2)
	var soft := replay(menu, car, 3)
	var off := replay(menu, car, 1)
	var automatic := replay(menu, car, 0)
	var enabled: bool = args.has("--unbound-p3-counter-strength")
	check(car.p3_counter_strength == enabled, "launch flag")
	var ratio := 0.5 if enabled else 1.0
	for i in full.size():
		check(is_zero_approx(off[i]), "off tick %d" % i)
		check(is_equal_approx(automatic[i], full[i]), "comfort default tick %d" % i)
		check(is_equal_approx(soft[i], ratio * full[i]), "soft tick %d" % i)
	check(is_equal_approx(full[0],0.04) and is_equal_approx(full[27],0.38) and is_equal_approx(full[55],-0.38), "on first tick and both caps")
	menu.controls.aid_counter.item_selected.emit(0)
	menu.controls.drive.item_selected.emit(2)
	car._steer(1.0 / 60.0, 25.0, 12.0, 1.0, 0.8)
	check(not car.counter_enabled and is_zero_approx(car.correction), "Drift automatic still off")
	var share: float = 0.45 if lab.offroad else (1.0 if lab.hatch else 0.0)
	check(is_equal_approx(float(car.spec.front_drive),share), "model identity")
	print("P3 mode=", enabled, " scene=",lab_path," front_drive=",share,
		" full_rad=",full[27]," soft_rad=",soft[27]," checks=",checks," failures=",failures)
	menu._cancel()
	if lab.vehicle_audio:
		lab.vehicle_audio.bind_vehicle(null)
	var spec_name := "Offroad" if lab.offroad else ("Hatch" if lab.hatch else "VehicleSpec")
	lab.queue_free()
	await process_frame
	if args.has("--p3-road"):
		paused = false
		await road_suite(spec_name)
		print("P3_ROAD_DONE checks=",checks," failures=",failures)
	quit(1 if failures else 0)

# Closed-loop chassis/tire/controller. Only the single rolling-start disturbance is
# seeded; subsequent body motion is entirely solved by Jolt and tire forces.
func road_suite(model: String) -> void:
	var road := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(450, 2, 450)
	shape.shape = box
	road.position.y = -1
	road.collision_layer = 33
	road.collision_mask = 16
	road.set_meta("surface","dry")
	road.add_child(shape)
	root.add_child(road)
	for wet in [false,true]:
		for side in [-1,1]:
			for choice in [1,2,3]:
				var body = load("res://vehicles/unbound/core/Sport.tscn").instantiate()
				check(body.get_script() == staged, "road fixture candidate identity")
				body.spec = load("res://vehicles/unbound/core/"+model+".tres")
				load("res://game/interaction/VehicleAdapter.gd").configure_body(body)
				body.position = Vector3.UP * 0.15
				root.add_child(body)
				body.set_drive_mode(0)
				var cfg := {}
				for key in ["abs","tcs","esc","counter","speed","drift","parking","shift","start","split"]:
					cfg["aid_"+key]=1
				cfg.aid_counter=choice
				body.set_assists(cfg)
				body.set_road_wetness(float(wet))
				for _i in 90: await physics_frame
				check(body.wheels.all(func(w): return w.grounded) and body.linear_velocity.length()<0.1, "settled chassis")
				body.linear_velocity=Vector3(3.8*side, 0, -20.0)
				body.angular_velocity=Vector3.UP*0.25*side
				body.gear=2
				for w in body.wheels: w.omega=20.0/w.rest.y
				var peak := 0.0
				var max_corr := 0.0
				var peak_yaw := 0.0
				var energy := 0.0
				var air := 0
				var stable := 0
				var beta := 0.0
				var trace := ""
				for k in 150:
					var steer: float = 0.16*side if k>=35 and k<52 else 0.0
					body.set_command(steer,0.12,0,0,false)
					await physics_frame
					var vel: Vector3 = body.global_basis.inverse()*body.linear_velocity
					beta = rad_to_deg(atan2(vel.x, absf(vel.z)))
					peak = maxf(peak,absf(beta))
					peak_yaw = maxf(peak_yaw,absf(body.angular_velocity.y))
					max_corr = maxf(max_corr,absf(body.correction))
					energy += absf(body.correction)/60.0
					air += int(not body.wheels.all(func(w): return w.grounded))
					stable = stable+1 if k>=52 and absf(beta)<1.0 and absf(body.angular_velocity.y)<0.05 else 0
					trace += "%.4f,%.4f,%.4f,%.4f,%.4f,%.4f;" % [body.position.x,body.position.z,beta,body.angular_velocity.y,body.correction,body.steering]
				check(body.position.is_finite() and is_finite(peak) and air==0,"finite grounded trajectory")
				check(max_corr < 0.000001 if choice==1 else max_corr>0.005,"counter intervention in road test")
				var row := {"model":model, "wet":wet, "side":side, "choice":choice, "ticks":150, "sha_trace_1e4":trace.sha256_text(), "abs_beta_peak_deg":peak, "abs_yaw_peak_rad_s":peak_yaw, "abs_correction_peak_rad":max_corr, "abs_correction_integral_rad_s":energy, "tail_settled_ticks":stable, "end_beta_deg":beta, "end_speed_kmh":body.linear_velocity.length()*3.6, "airborne_ticks":air}
				print("P3_ROAD ", JSON.stringify(row))
				body.free()
				for _i in 3: await physics_frame
	road.free()
