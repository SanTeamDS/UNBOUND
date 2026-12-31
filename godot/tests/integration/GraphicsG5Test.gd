extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failures += int(not ok)

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	for i in 30: await physics_frame
	var p = w.presentation
	var d = w.city.district
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	w.menu._profile(5 if forward else 2)
	w.menu.state.merge({"weather":0,"night":0,"city_detail":2},true)
	w.menu._apply()
	p.set_process(false)
	p._wind = 0.999
	p._gust = 0.0
	p._update_atmosphere(1.0)
	check(p._sent_gust == 0.0 and p._sent_sun != Vector4.INF, "First frame initializes global weather")
	var sunlight: Vector4 = p._sent_sun
	p._update_atmosphere(0.0)
	check(p._sent_sun == sunlight, "Static sun remains stable")
	check(is_equal_approx(p._wind,0.0005), "Wind wraps without resetting the gust")
	check(p.env.fog_enabled and p.env.fog_depth_begin >= 10 and p.env.fog_sky_affect == 0, "Clear foreground and sky")
	var dry: float = p.env.fog_density
	var leaves := 0
	var wood := 0
	var crowns := 0
	var trunks := 0
	for node in d.plant_nodes:
		if node.get_meta("rank") == 0:
			if node.material_override == d.foliage and node.multimesh.instance_count == 90:
				crowns += 1
			elif node.material_override == d.mat.bark and node.multimesh.instance_count == 21:
				trunks += 1
		if node.material_override == d.foliage:
			leaves += node.multimesh.instance_count
		elif node.material_override == d.mat.bark:
			wood += node.multimesh.instance_count
	check(leaves == 1260 and wood == 189, "Nine trees, full leaf and branch batches")
	check(crowns == 9 and trunks == 9, "Independent culling for each permanent crown and trunk")
	check(d.foliage.get_shader_parameter("spray") == d.mat.leaf.albedo_texture, "Original alpha texture")
	if forward:
		var sky_map = p.sky.get_shader_parameter("hemisphere")
		check(d.road_finish.get_shader_parameter("cloud_map") == sky_map and
			d.road_paint.get_shader_parameter("cloud_map") == sky_map, "Road and paint share the sky")
	else:
		check(d.close_materials.is_empty() and not d.road_paint, "Mobile omits cloud projection")
	w.menu.state.weather = 3
	w.menu._apply()
	p._update_atmosphere(0.5)
	check(is_equal_approx(p._gust,0.2) and p.env.fog_density > dry, "Storm ramps wind and haze")
	check(p._sent_gust == p._gust and p._sent_sun.w == 0.0, "Storm updates gust and extinguishes cloud shadows")
	d.set_detail_level(0)
	check(not d.foliage.get_shader_parameter("flutter"), "Economy skips leaf flutter")
	d.set_detail_level(2)
	check(d.foliage.get_shader_parameter("flutter"), "Restore leaf flutter")
	var night = w.get_node("Night")
	w.menu.state.merge({"weather":0,"night":4},true)
	w.menu._apply()
	var max_step := 0.0
	for i in 720:
		var energy: float = p.env.fog_light_energy
		night._process(0.5)
		p._update_atmosphere(0.5)
		max_step = maxf(max_step,absf(energy-p.env.fog_light_energy))
	check(max_step < 0.035 and p._wind >= 0 and p._wind < 1, "Two accelerated 180 s cycles")
	w.select_map(1)
	check(not p.env.fog_enabled, "No district haze on empty map")
	for i in 10: await physics_frame
	w.select_map(0)
	check(p.env.fog_enabled, "District atmosphere restored")
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	# Fixed simulation frames can finish before the audio mixer releases stopped voices.
	var deadline := Time.get_ticks_msec() + 150
	while Time.get_ticks_msec() < deadline:
		OS.delay_msec(4)
		await process_frame
	quit(int(failures > 0))
