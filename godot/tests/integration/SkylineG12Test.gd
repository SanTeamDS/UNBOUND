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
	for i in 12: await physics_frame
	var d = w.city.district
	var p = w.presentation
	var bank := d.get_node("HarborSkyline") as MultiMeshInstance3D
	var batch := bank.multimesh
	var mat := bank.material_override as ShaderMaterial
	print("Skyline instances ",batch.instance_count," district batches ",d.batches," shapes ",d.touches)
	check(batch.instance_count > 150 and batch.instance_count < 320 and batch.mesh.get_surface_count()==1,"One skyline batch")
	check(bank.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and
			bank.gi_mode==GeometryInstance3D.GI_MODE_DISABLED,"No shadow or GI passes")
	check(bank.find_children("*","CollisionObject3D").is_empty() and bank.find_children("*","Light3D").is_empty(),"No skyline bodies or light nodes")
	check(not d.mat.has("horizon"),"No duplicate painted skyline")
	var outside := true
	var extent := 0.0
	var towers := 0
	var facades := 0
	var playable := AABB(Vector3(-46,-2,-40),Vector3(92,75,80))
	# Dummy rendering has no GPU instance buffer to read back.
	var layout := preload("res://game/world/slice_district/HarborSkyline.gd").new()
	layout.layout()
	var dummy := DisplayServer.get_name()=="headless"
	check(layout._poses.size()==batch.instance_count,"Complete instance buffer")
	for i in batch.instance_count:
		var pose := layout._poses[i] if dummy else batch.get_instance_transform(i)
		var bounds := pose * batch.mesh.get_aabb()
		outside = outside and not bounds.intersects(playable)
		extent = maxf(extent,pose.origin.length()+bounds.size.length()*0.5)
		if bounds.size.y>30: towers += 1
		if (layout._colors[i] if dummy else batch.get_instance_custom_data(i)).a>0.5: facades += 1
	check(outside and towers >= 8 and facades > 55,"Factories and towers outside playable area")
	check(w.player.camera.far > extent+64.0,"Far bank fits pedestrian camera from opposite corner")
	var windows = mat.get_shader_parameter("windows")
	check(windows.get_width()==256 and windows.get_height()==256,"Window atlas")
	if DisplayServer.get_name()!="headless":
		var im = windows.get_image()
		check(im.has_mipmaps() and im.get_pixel(0,0).r==0.0 and im.get_pixel(2,5).r>0.4,"Filtered facade masks")
	var cover = d.cover
	var mask = cover.plaza_tiles.get_shader_parameter("contacts")
	check(mask != null and mask==cover.runway.get_shader_parameter("contacts") and
			mask==cover.dry_plaza.get_shader_parameter("contacts"),"Shared wet and dry yard contact")
	if not dummy:
		var ao = mask.get_image()
		check(ao.get_pixel(328,252).r > 0.9 and ao.get_pixel(328,280).r < 0.01,"Occlusion at block, clean open paving")
	var shapes: int = d.touches
	var lights: int = d.find_children("*","Light3D").size()
	for mode in [0,3,1]:
		w.menu.state.merge({"weather":0,"night":mode},true)
		w.menu._apply()
		p._update_atmosphere(0.0)
		if mode==3: check(p.sun.directional_shadow_pancake_size>95,"Low sun covers far casters")
		if mode==0: check(p.sun.directional_shadow_pancake_size<=21,"Compact daytime shadow depth")
		var cycle: Vector3 = mat.get_shader_parameter("cycle")
		check(cycle.is_equal_approx({0:Vector3.ZERO,3:Vector3.RIGHT,1:Vector3.UP}[mode]),"Light phase %d"%mode)
	d.set_lamps_enabled(false)
	check(not mat.get_shader_parameter("lamps"),"Lamp switch")
	d.set_lamps_enabled(true)
	w.menu.state.weather=3
	w.menu._apply()
	p._update_atmosphere(0.0)
	check(mat.get_shader_parameter("cycle").z==1.0,"Storm")
	for level in [0,1,2]:
		d.set_detail_level(level)
		d.set_density(level)
	check(bank.multimesh==batch and mat.get_shader_parameter("windows")==windows and bank.visible,"Stable across quality presets")
	check(d.touches==shapes and d.find_children("*","Light3D").size()==lights,"Stable physics and lights")
	if RenderingServer.get_current_rendering_method()=="forward_plus":
		for profile in [6,8]:
			w.menu._profile(profile)
			w.menu.state.night = 2
			w.menu._apply()
			p._update_atmosphere(0.0)
			var sun := p.sun as DirectionalLight3D
			var first := sun.directional_shadow_split_1*sun.directional_shadow_max_distance
			check(is_equal_approx(first,4.5) and
					is_equal_approx(sun.directional_shadow_split_2*sun.directional_shadow_max_distance,14.0) and
					sun.directional_shadow_split_3 > sun.directional_shadow_split_2 and
					is_equal_approx(sun.shadow_blur,1.6) and sun.directional_shadow_blend_splits and
					sun.directional_shadow_pancake_size>100,"Dawn cascades %d"%profile)
	w.select_map(1)
	check(not bank.is_inside_tree(),"No skyline on empty map")
	for i in 4: await physics_frame
	w.select_map(0)
	check(bank.is_inside_tree() and bank.multimesh==batch,"Reuses skyline on return")
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	# The audio mixer releases stopped rain and engine voices in real time.
	# A fixed-step headless frame can finish before the next mixer callback.
	var deadline := Time.get_ticks_msec() + 150
	while Time.get_ticks_msec() < deadline:
		OS.delay_msec(4)
		await process_frame
	print("G12 failures ",failures)
	quit(int(failures > 0))
