extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1

func run() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	var world := preload("res://game/world/native_test_world.gd").new()
	var camera := Camera3D.new()
	var sun := DirectionalLight3D.new()
	var env := WorldEnvironment.new()
	var presentation := preload("res://game/services/WorldPresentation.gd").new()
	for node in [world, camera, sun, env, presentation]:
		scene.add_child(node)
	world.setup(camera)
	presentation.setup(world, env, sun, camera)
	var car: RigidBody3D = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	preload("res://game/interaction/VehicleAdapter.gd").configure_body(car)
	car.transform = world.get_vehicle_spawn()
	car.position = Vector3(-4, 0.12, -20.3)
	scene.add_child(car)
	presentation.set_vehicle(car)
	var map: RefCounted = world.district.water_map
	var road: StandardMaterial3D = world.district.mat.asphalt
	var district = world.district
	world.set_detail_level(2)
	var finish: ShaderMaterial = district.road_finish
	var atlas: Texture2D = finish.get_shader_parameter("wear")
	var strips := 0
	for node in district.get_children():
		if node is MultiMeshInstance3D and node.name.begins_with("asphalt_box"):
			check(node.material_override == finish, "Shared road shader")
			strips += node.multimesh.instance_count
	check(strips == 4 and atlas.get_size() == Vector2(2048,1024), "Four strips share one wear atlas")
	check(finish.get_shader_parameter("relief") == road.normal_texture and
			finish.get_shader_parameter("finish") == road.roughness_texture, "Original PBR maps")
	var center := Vector3(8, 0, -20.3)
	check(car.water_map == map, "Sport samples Riverside basins")
	check(road.next_pass == null and map.depth_mm(center, car.road_wetness) == 0, "dry road")
	presentation.set_weather_mode(3)
	check(road.next_pass == map.surface and map.surface.get_shader_parameter("basins") == map.texture, "shared asphalt texture")
	check(finish.next_pass == map.surface and is_equal_approx(finish.get_shader_parameter("rough"), road.roughness), "Wet high-detail road")
	for level in [1,0,2]:
		world.set_detail_level(level)
		check(district.road_finish == finish and finish.next_pass == map.surface and
				finish.get_shader_parameter("detail") == level, "Retain wet finish at detail %d" % level)
		if level < 2:
			for node in district.surface_batches:
				check(node.material_override == district.mat[district.surface_batches[node]], "Standard masonry restored")
	check(map.depth_mm(center, car.road_wetness) > 15.0, "deep goods lane basin")
	check(map.depth_mm(Vector3(12, 0, 11.25), 1) > 14 and map.depth_mm(Vector3(12, 0, 13), 1) == 0, "split water on Quay Street")
	check(map.depth_mm(center + Vector3.RIGHT * 128, 1) == 0 and map.depth_mm(Vector3.ZERO, 1) == 0, "no repeating basins or training yard water")
	if "--capture-water" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		camera.look_at_from_position(Vector3(4, 3.5, 14), Vector3(12, 0, 11.25))
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("user://riverside-water.png") == OK, "capture")
	presentation.set_quality("effects", false)
	for i in 90:
		await physics_frame
	car.linear_velocity = Vector3.RIGHT * 32
	for wheel in car.wheels:
		wheel.omega = 32 / wheel.rest.y
	var peak_depth := 0.0
	var peak_lift := 0.0
	for i in 42:
		await physics_frame
		for wheel in car.wheels:
			peak_depth = maxf(peak_depth, wheel.depth_mm)
			peak_lift = maxf(peak_lift, wheel.hydro)
	print("Peak depth mm ", peak_depth, " lift ", peak_lift)
	check(peak_depth > 10 and peak_lift > 0.35, "real wheel aquaplanes with particles off")
	presentation.set_weather_mode(1)
	presentation._process(15.0)
	check(is_equal_approx(map.surface.get_shader_parameter("wet"), car.road_wetness) and map.depth_mm(center, car.road_wetness) < 14, "drying synchronized")
	presentation.set_weather_mode(0)
	await physics_frame
	await physics_frame
	check(road.next_pass == null and finish.next_pass == null and finish.get_shader_parameter("wetness") == 0.0 and car.wheels.all(func(w): return w.depth_mm == 0 and w.hydro == 0), "dry reset")
	presentation.set_vehicle(null)
	check(car.water_map == null, "unbind")
	scene.queue_free()
	await process_frame
	quit(failures)
