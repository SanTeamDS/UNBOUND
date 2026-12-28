extends SceneTree
class P4Gate extends RefCounted:
	## QA ONLY. For a registered, immutable horizontal box fixture with a complete
	## list of potential movers. Never enable on an arbitrary/streamed city tile.
	const ENTER_DIST := 45.0
	const LEAVE_DIST := 32.0
	const DWELL_TICKS := 180
	var settled := 0
	var armed := false
	var sleeps := 0
	var wakes := 0

	func wake(body: RigidBody3D) -> void:
		settled = 0
		if armed:
			wakes += 1
			body.sleeping = false
			body.can_sleep = false
			armed = false

	func step(body: RigidBody3D, adapter: Node, focus: Vector3,
			registered_movers: Array, slab: StaticBody3D, floor_shape: CollisionShape3D,
			expected_pose: Transform3D, expected_size: Vector3, tick: float) -> void:
		# Fail closed on missing support, replacing the shape or moving support. The
		# fixture is *only* this known immobile box. Production needs invalidation
		# for cell streaming, support RID/shape generation and dynamic road changes.
		if not is_instance_valid(slab) or not slab.is_inside_tree() or not is_instance_valid(floor_shape) or floor_shape.get_parent() != slab or floor_shape.disabled or not floor_shape.shape is BoxShape3D or floor_shape.shape.size != expected_size or floor_shape.global_transform != expected_pose or (slab.collision_layer & 32) == 0 or slab.constant_linear_velocity != Vector3.ZERO or slab.constant_angular_velocity != Vector3.ZERO:
			wake(body)
			return
		if adapter.is_occupied() or not adapter._parking or body.pending_reset != null or body.road_wetness != 0.0 or body.water_map != null or not focus.is_finite() or not adapter.can_transition() or body.linear_velocity.length() > 0.025 or body.angular_velocity.length() > 0.015 or body.global_basis.y.dot(Vector3.UP) < 0.999:
			wake(body)
			return
		if body.global_position.distance_squared_to(focus) <= pow(LEAVE_DIST if armed else ENTER_DIST, 2):
			wake(body)
			return
		# Dynamic closure of the fixture is known. A newly registered/teleported
		# mover must wake affected sleepers before the next physics step.
		for mover in registered_movers:
			if not is_instance_valid(mover) or not mover.is_inside_tree():
				wake(body)
				return
			if mover == body:
				continue
			var distance := body.global_position.distance_to(mover.global_position)
			var velocity: Vector3 = mover.linear_velocity
			if distance <= 4.5 or (velocity.length() >= 0.05 and distance <= 12.0 + velocity.length() * maxf(0.25, 2.0 * tick)):
				wake(body)
				return
		if armed and not body.sleeping: # Jolt woke on a collision/external impulse.
			wake(body)
			return
		var plane_y := expected_pose.origin.y + 0.5 * expected_size.y
		for w in body.wheels:
			# Do not suspend a car with tire heat/rotation to dissipate or wet tires.
			var local_point := expected_pose.affine_inverse() * Vector3(w.contact_point)
			if not w.grounded or w.load_n <= 0.0 or w.surface != "dry" or w.normal.y < 0.999 or absf(w.omega) > 0.12 or absf(w.condition.temperature_c - 20.0) > 0.05 or absf(w.contact_point.y - plane_y) > 0.002 or absf(local_point.x) > expected_size.x * 0.5 - 1.0 or absf(local_point.z) > expected_size.z * 0.5 - 1.0:
				wake(body)
				return
		if not armed:
			settled += 1
			if settled >= DWELL_TICKS:
				body.can_sleep = true
				body.sleeping = true
				armed = true
				sleeps += 1

class P4Bench extends Node3D:
	## Standalone QA scene; this script never attaches to the gameplay World.
	const CHASSIS = preload("res://vehicles/unbound/core/Sport.tscn")
	const HATCH = preload("res://vehicles/unbound/core/Hatch.tres")
	const OFFROAD = preload("res://vehicles/unbound/core/Offroad.tres")
	const ADAPTER = preload("res://game/interaction/VehicleAdapter.gd")
	const VIEW = preload("res://vehicles/unbound/view/VehicleView.gd")
	const GATE = P4Gate
	var cars: Array = []
	var adapters: Array = []
	var gates: Array = []
	var count := 3
	var dormant := false
	var validate := false
	var renders := false
	var marked := false
	var physics_ticks := 0
	var frame_idx := 0
	var prior_clock := 0
	var begin_us := 0
	var run_seconds := 30.0
	var warm_seconds := 10.0
	var start_ticks := 0
	var stall_counter := 0
	var frames := PackedFloat64Array()
	var gpu := PackedFloat64Array()
	var render_cpu := PackedFloat64Array()
	var physics_samples := PackedFloat64Array()
	var ray0 := PackedInt64Array()
	var slab := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	const FLOOR_SIZE := Vector3(800.0, 0.4, 800.0)
	var floor_pose := Transform3D.IDENTITY
	var focus := Vector3.ZERO
	var failures: Array[String] = []
	var initial_position := Vector3.ZERO
	var runid := ""
	var display := ""
	var run_config := {}
	var stage := 0
	var stage_ticks := 0

	func option(key: String, fallback: String) -> String:
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--p4-" + key + "="):
				return a.get_slice("=", 1)
		return str(run_config.get(key, ProjectSettings.get_setting("qa_p4/" + key, fallback)))

	func _ready() -> void:
		if FileAccess.file_exists("user://p4-config.json"):
			var config = JSON.parse_string(FileAccess.get_file_as_string("user://p4-config.json"))
			if config is not Dictionary: push_error("P4 bad QA config"); get_tree().quit(2); return
			run_config=config
		count = int(option("count", "3"))
		var mode := option("mode", "stock")
		runid = option("id", "qa-" + str(Time.get_unix_time_from_system()).replace(".", "_"))
		if count not in [1,3,10,25] or mode not in ["stock","sleep","validate"] or runid != runid.validate_filename() or runid.is_empty():
			push_error("P4 invalid count/mode/id"); get_tree().quit(2); return
		dormant = mode != "stock"
		validate = mode == "validate"
		if validate and count < 3:
			push_error("validation needs >=3 cars"); get_tree().quit(2); return
		warm_seconds = clampf(float(option("warm", "10")), 6.0, 180.0)
		run_seconds = clampf(float(option("duration", "30")), 2.0, 180.0)
		display = DisplayServer.get_name()
		renders = display != "headless"
		slab.collision_layer = 33; slab.collision_mask = 0
		slab.set_meta("surface","dry")
		var box := BoxShape3D.new()
		box.size = FLOOR_SIZE; floor_shape.shape = box
		floor_shape.position.y = -0.5 * FLOOR_SIZE.y
		slab.add_child(floor_shape); add_child(slab)
		floor_pose = floor_shape.global_transform
		if renders:
			var road := MeshInstance3D.new()
			var plane := BoxMesh.new(); plane.size = FLOOR_SIZE
			road.mesh = plane; road.position.y = floor_shape.position.y
			var material := StandardMaterial3D.new(); material.albedo_color=Color(0.25,0.27,0.28)
			road.material_override = material; add_child(road)
			var light := DirectionalLight3D.new(); light.rotation_degrees = Vector3(-55,-35,0)
			light.shadow_enabled=true; add_child(light)
			var camera := Camera3D.new(); camera.position = Vector3(26,16,43); add_child(camera)
			camera.look_at(Vector3(-5,0,1)); camera.make_current()
			RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
		for i in count:
			var b = CHASSIS.instantiate()
			if i % 3 == 1: b.spec = HATCH
			if i % 3 == 2: b.spec = OFFROAD
			ADAPTER.configure_body(b)
			var spawn := Vector3(-72,0.14,0) if i == 0 else Vector3(8.0 * ((i-1)%5-2),0.14,7.0 * (floori((i-1)/5.0)-2))
			b.position = spawn; add_child(b); b.reset_vehicle(b.global_transform)
			var v = null
			if renders:
				v = VIEW.new(); b.add_child(v); v.attach(b)
			var a = ADAPTER.new(); b.add_child(a); a.bind(b,null,v)
			cars.append(b); adapters.append(a); gates.append(GATE.new())
		focus = cars[0].global_position
		prior_clock = Time.get_ticks_usec()
		begin_us = prior_clock
		# Need 180 ticks of genuine rest before asserting sleep. Timed runs remain
		# one active (moving at walking speed) plus N-1 unoccupied vehicles.
		if not validate and not adapters[0].claim_driver(self):
			push_error("cannot claim active car"); get_tree().quit(2)

	func _physics_process(dt: float) -> void:
		if cars.is_empty(): return
		physics_ticks += 1
		# Drive the active car on a mild loop; full original solver in A and B.
		if not validate:
			if physics_ticks == 1: adapters[0].submit_drive_command(self,0,0,0)
			elif physics_ticks >= 30:
				var speed: float = cars[0].linear_velocity.length()
				adapters[0].submit_drive_command(self, 0.60, clampf(0.12 * (4.0 - speed),0.0,0.35), 0.0)
			focus = cars[0].global_position
		if dormant:
			for i in range(1,cars.size()):
				gates[i].step(cars[i],adapters[i],focus,cars,slab,floor_shape,floor_pose,FLOOR_SIZE,dt)
		if validate: check_sequence()

	func check_sequence() -> void:
		stage_ticks += 1
		var b = cars[1]
		if stage == 0 and stage_ticks >= 480:
			if not b.sleeping or not gates[1].armed: failures.append("did not sleep on certified flat support")
			initial_position = b.global_position; focus=b.global_position; next_stage()
		elif stage == 1 and stage_ticks >= 2:
			if b.sleeping or b.can_sleep: failures.append("did not wake on near focus")
			focus=cars[0].global_position; next_stage()
		elif stage == 2 and stage_ticks >= 300:
			if not b.sleeping: failures.append("did not re-enter sleep after dwell")
			b.apply_central_impulse(Vector3.RIGHT*b.mass*2.0); next_stage()
		elif stage == 3 and stage_ticks >= 5:
			if b.sleeping or b.linear_velocity.length()<0.1: failures.append("Jolt external impact did not wake/move")
			b.reset_vehicle(Transform3D(Basis.IDENTITY,initial_position))
			adapters[1].clear_drive(); next_stage()
		elif stage == 4 and stage_ticks >= 360:
			if not b.sleeping: failures.append("did not sleep after reset")
			if not adapters[1].claim_driver(self): failures.append("claim driver failed")
			next_stage()
		elif stage == 5 and stage_ticks >= 2:
			if b.can_sleep or b.sleeping: failures.append("did not wake after claim")
			adapters[1].release_driver(self); next_stage()
		elif stage == 6 and stage_ticks >= 300:
			if not b.sleeping: failures.append("did not sleep before support removal")
			floor_shape.set_deferred("disabled",true); next_stage()
		elif stage == 7 and stage_ticks >= 20:
			if b.sleeping or b.global_position.y >= initial_position.y-0.01: failures.append("support loss left car in air")
			print("P4_VALIDATE ", JSON.stringify({"failures":failures,"sleeps":gates[1].sleeps,"wakes":gates[1].wakes,"count":count}))
			get_tree().quit(0 if failures.is_empty() else 1)

	func next_stage() -> void:
		stage += 1; stage_ticks = 0

	func counters() -> PackedInt64Array:
		var a := PackedInt64Array([0,0,0,0])
		for b in cars:
			for wheel in b.wheels:
				if "p4_rays" not in wheel: return PackedInt64Array()
				a[0] += int(wheel.p4_rays); a[1] += int(wheel.p4_ray_us)
				a[2] += int(wheel.p4_substeps); a[3] += int(wheel.p4_probes)
		return a

	func signal_host(which: String) -> void:
		var folder := OS.get_environment("P4_IPC")
		if folder.is_empty(): return
		var marker := FileAccess.open(folder.path_join(which),FileAccess.WRITE)
		if marker:
			marker.store_string(runid)
			marker.close()

	func _process(_delta: float) -> void:
		if cars.is_empty() or validate: return
		var now := Time.get_ticks_usec(); var interval := (now-prior_clock)/1000.0; prior_clock=now
		if not marked:
			if now-begin_us < warm_seconds*1000000.0: return
			marked=true; begin_us=now; start_ticks=physics_ticks; ray0=counters()
			signal_host("start")
			return
		frame_idx += 1; frames.append(interval)
		# Guard against unrestricted headless use or a clock configuration mistake.
		if frame_idx > 90000:
			push_error("P4 excessive frame sample count; use a capped desktop run"); get_tree().quit(2); return
		if interval > 33.33334: stall_counter += 1
		if renders:
			var rid := get_viewport().get_viewport_rid()
			var g := RenderingServer.viewport_get_measured_render_time_gpu(rid)
			var c := RenderingServer.viewport_get_measured_render_time_cpu(rid)
			if g > 0.0: gpu.append(g)
			if c > 0.0: render_cpu.append(c)
		var ph := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		if ph > 0.0: physics_samples.append(ph * 1000.0)
		if now-begin_us < run_seconds*1000000.0: return
		set_process(false); set_physics_process(false)
		signal_host("end")
		if not OS.get_environment("P4_IPC").is_empty(): OS.delay_msec(100) # post-window CPU retrieval only
		var rays=counters()
		var diff: Variant = null
		if rays.size() == 4 and ray0.size() == 4:
			diff=[rays[0]-ray0[0],rays[1]-ray0[1],rays[2]-ray0[2],rays[3]-ray0[3]]
		var slept := 0; var asleep_at_end := 0
		for i in range(1,cars.size()):
			slept += gates[i].sleeps
			asleep_at_end += int(cars[i].sleeping)
		var payload := {"schema":1,"id":runid,"engine":Engine.get_version_info().string,"physics_engine":ProjectSettings.get_setting("physics/3d/physics_engine"),"os":OS.get_name(),"device_model":OS.get_model_name(),"display":display,"renderer":RenderingServer.get_current_rendering_method() if renders else "headless","headless":not renders,"viewport":str(get_viewport().size),"vsync":DisplayServer.window_get_vsync_mode() if renders else -1,"physics_hz":Engine.physics_ticks_per_second,"mode":"sleep" if dormant else "stock","count":count,"warm_s":warm_seconds,"wall_s":(now-begin_us)/1000000.0,"physics_ticks":physics_ticks-start_ticks,"frames":frame_idx,"wall_ms":frames,"viewport_gpu_ms":gpu,"viewport_render_cpu_ms":render_cpu,"sampled_engine_physics_ms":physics_samples,"wall_over_33_333ms":stall_counter,"diagnostic_counters_ray_count_ray_wall_us_substeps_probes":diff,"sleeps_since_start":slept,"asleep_at_end":asleep_at_end,"active_end_m":str(cars[0].global_position),"active_end_mps":cars[0].linear_velocity.length()}
		var path := "user://p4-" + runid + ".json"
		if FileAccess.file_exists(path):
			push_error("P4 refuses to overwrite an existing run"); get_tree().quit(2); return
		var f := FileAccess.open(path,FileAccess.WRITE)
		if f == null: push_error("P4 cannot open run output"); get_tree().quit(2); return
		f.store_string(JSON.stringify(payload)); f.close()
		print("P4_OUTPUT ", ProjectSettings.globalize_path(path), " rows=",frame_idx)
		get_tree().quit(0)


func _initialize() -> void:
	var prefix := OS.get_environment("P4_PROFILE").replace("\\","/").simplify_path().to_lower()
	var actual := ProjectSettings.globalize_path("user://").replace("\\","/").simplify_path().to_lower()
	if prefix.is_empty() or not actual.begins_with(prefix+"/"):
		printerr("P4 refused nonisolated user://"); quit(2); return
	_start.call_deferred()

func _start() -> void:
	root.add_child(P4Bench.new())
