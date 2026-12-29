extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failures += int(not ok)

func run() -> void:
	var world = load("res://game/World.tscn").instantiate()
	root.add_child(world)
	for i in 12:
		await physics_frame
	var district = world.city.district
	var windows: ShaderMaterial = district.mat.storefront
	var signs: ShaderMaterial = district.mat.signage
	var lights: int = district.find_children("*", "Light3D", true, false).size()
	var batches: int = district.batches
	var panes := 0
	var panels := 0
	var atlas_batches := 0
	var grouped := true
	var ids := {}
	var seeds := {}
	for node in district.get_children():
		if not node is MultiMeshInstance3D or node.material_override not in [windows, signs]:
			continue
		var mm: MultiMesh = node.multimesh
		if node.get_meta("rank") == 0:
			atlas_batches += 1
			grouped = grouped and node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		grouped = grouped and mm.use_custom_data and not mm.use_colors and mm.mesh is QuadMesh
		if node.material_override == windows:
			panes += mm.instance_count
		else:
			panels += mm.instance_count
		if DisplayServer.get_name() != "headless":
			for i in mm.instance_count:
				var data := mm.get_instance_custom_data(i)
				if node.material_override == windows:
					ids[int(data.r)] = true
					seeds[data.g] = true
				else:
					grouped = grouped and data.r >= 0 and data.r < 16
	print("Windows ", panes, " signs ", panels, " batches ", batches)
	check(grouped and panes > 50 and panels >= 10, "Facade batches")
	check(atlas_batches == 2, "One permanent batch per opaque facade atlas")
	if DisplayServer.get_name() != "headless":
		check(ids.size() == 8 and seeds.size() > panes / 2, "Atlas and per-window variation")
	district.set_lamps_enabled(true)
	district.apply_weather_state(true, 1.0, 1.0)
	check(windows.get_shader_parameter("lights_on") and signs.get_shader_parameter("lights_on"), "Night")
	district.set_lamps_enabled(false)
	check(not windows.get_shader_parameter("lights_on") and not signs.get_shader_parameter("lights_on") and windows.get_shader_parameter("night"), "Dark without lamps")
	district.apply_weather_state(true, 0.3, 1.0)
	check(is_equal_approx(windows.get_shader_parameter("wetness"), 0.3), "Wet glass during drying")
	district.set_lamps_enabled(true)
	district.apply_weather_state(false, 0.0, 0.0)
	check(not windows.get_shader_parameter("lights_on") and not signs.get_shader_parameter("lights_on") and windows.get_shader_parameter("wetness") == 0.0, "Dry day")
	check(district.batches == batches and district.find_children("*", "Light3D", true, false).size() == lights, "Stable batches and lights")
	world.vehicle_audio.bind_vehicle(null)
	world.queue_free()
	await process_frame
	print("G7 failures ", failures)
	quit(int(failures > 0))
