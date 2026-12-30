extends SceneTree

var failures := 0

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ")+label)
	failures += int(not ok)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	for i in 12: await physics_frame
	var forward := RenderingServer.get_current_rendering_method()=="forward_plus"
	var base := float(ProjectSettings.get_setting("rendering/textures/default_filters/texture_mipmap_bias"))
	var menu = w.menu
	menu.state.merge({"aa":4 if forward else 2,"filter":0,"probe":int(forward),"split":1,"distance":4,"shadow":2},true)
	menu._apply()
	var sun := w.get_node("Sun") as DirectionalLight3D
	check(sun.directional_shadow_blend_splits and is_equal_approx(sun.directional_shadow_split_1*sun.directional_shadow_max_distance,16.0),"Two blended cascades")
	if forward:
		check(root.use_taa and root.texture_mipmap_bias>base,"TAA mip compensation")
		menu.state.filter=2
		for i in 3: menu.apply_scale(0.85)
		check(root.scaling_3d_mode==Viewport.SCALING_3D_MODE_FSR2 and not root.use_taa and root.msaa_3d==0 and root.screen_space_aa==0,"FSR2 owns history")
		menu.apply_scale(1.15)
		check(root.use_taa and root.scaling_3d_mode==Viewport.SCALING_3D_MODE_BILINEAR,"TAA restored above native")
		var probe = w.get_node("LocalReflection")
		probe._process(1.0)
		var point: Vector3 = probe.global_position
		probe.phase=0.999
		check(is_zero_approx(w.get_node("Night").get_cycle_phase()),"Day starts at phase zero")
		probe._process(1.0)
		check(probe.global_position==point,"Cycle wrap keeps reflection")
	menu.state.merge({"aa":2,"filter":0},true)
	menu.apply_scale(1.0)
	check(not root.use_taa and root.msaa_3d==Viewport.MSAA_2X and is_equal_approx(root.texture_mipmap_bias,base),"MSAA restores base bias")
	var atlas := int(ProjectSettings.get_setting("rendering/lights_and_shadows/positional_shadow/atlas_size"))
	menu._profile(8 if forward else 2)
	menu._apply()
	check(root.positional_shadow_atlas_size == (4096 if forward else atlas),"Local shadow budget")
	check(not w.camera.attributes and w.presentation.env.glow_intensity <= 0.13,"Stable exposure and glow")
	if forward:
		check(root.texture_mipmap_bias < base and root.scaling_3d_scale == 1.0,"Native detail")
		menu._profile(3)
		menu._apply()
		check(root.positional_shadow_atlas_size == atlas and is_equal_approx(root.texture_mipmap_bias,base),"Restore low sampling and atlas")
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	print("G16 failures ",failures)
	quit(int(failures>0))
