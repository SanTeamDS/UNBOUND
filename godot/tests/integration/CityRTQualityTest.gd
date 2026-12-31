extends SceneTree
## Run on Vulkan with an isolated user profile. GPU readback is test-only.
signal frame_read(values: PackedFloat32Array)

func _initialize() -> void:
	run.call_deferred()

func read_frame(effect) -> void:
	assert(not effect._history_key.is_empty(), 'Reflection history requires motion vectors')
	assert(not effect._gi_key.is_empty() and effect._gi_frame > 1, 'GI history requires motion vectors')
	var data: PackedByteArray = effect._rd.buffer_get_data(effect._frame)
	frame_read.emit.call_deferred(data.to_float32_array())

func check_bounce_geometry() -> void:
	var effect = preload("res://game/services/WetRoadRT.gd").new()
	effect._meshes.append(PackedVector3Array([Vector3.ZERO,Vector3.RIGHT,Vector3.UP]))
	effect._meshes.append(PackedVector3Array([Vector3.ZERO,Vector3.UP,Vector3.BACK]))
	effect._static_mesh_count = 2
	for slot in [1,0,1]:
		effect._add_caster(slot,Transform3D.IDENTITY)
	effect._colors.append(Color.RED) # Actor IDs also precede the static offsets.
	var data: PackedFloat32Array = effect._pack_hit_data().to_float32_array()
	assert(data[0] == 4 and data[16] == 1)
	assert(data[20] == data[28])
	for i in 3:
		var start := 4 * (1 + int(data[20 + 4*i]))
		var n := Vector3(data[start],data[start+1],data[start+2])
		assert(n == (Vector3.BACK if i == 1 else Vector3.RIGHT))
	print("PASS RTGI shared normals")

func run() -> void:
	check_bounce_geometry()
	var world = load("res://game/World.tscn").instantiate()
	root.add_child(world)
	var menu = world.menu
	var keys := ["rtgi_quality","rt_shadow_quality","rt_reflection_quality"]
	var supported: bool = world.presentation.supports_city_rt()
	assert(menu.controls.has("rtao") == supported and menu.controls.has("rtao_quality") == supported)
	for key in keys:
		assert(menu.controls.has(key) == supported)
	assert(menu.preset.item_count == (menu.NAMES.size() if supported else menu.RT_BALANCE))
	for index in [menu.RT_BALANCE,menu.RT_QUALITY_PROFILE]:
		menu._profile(index)
		if not supported:
			assert(menu.state.preset == menu.default_profile and not menu.state.rt_master)
			continue
		var profile := ConfigFile.new()
		assert(profile.parse(menu._config().encode_to_text()) == OK)
		menu._reset_state()
		menu._restore(profile)
		assert(menu.state.preset == index and menu.state.rt_master and menu.state.rt_shadows)
		assert(menu.state.ao == 2 and menu.state.rt_wet_road and menu.state.fog and menu.state.probe)
		assert(menu.state.rtgi == int(index == menu.RT_QUALITY_PROFILE))
		assert(not menu.state.gi and not menu.state.auto_exposure)
		for key in keys: assert(menu.state[key] == 1 + menu.state.rtgi)
	print("PASS RT profiles")
	if not supported:
		print("PASS RT quality hidden")
		quit()
		return
	menu._profile(5)
	menu._apply()
	menu._change(1,"rtao")
	menu._change(2,"rtao_quality")
	for i in 12: await RenderingServer.frame_post_draw
	assert(world.presentation.road_rt.rtao and not world.presentation.env.ssao_enabled)
	assert(menu.controls.ao.disabled and not menu.controls.rtao_quality.disabled)
	menu._change(0,"rt_master")
	assert(world.presentation.env.ssao_enabled and not menu.controls.ao.disabled)
	menu._change(1,"rt_master")
	assert(menu.state.rtao and not menu.state.rt_shadows)
	menu._change(1,"weather")
	for key in keys:
		assert(menu.controls[key].disabled)
		menu._change(1,menu.RT_PARENT[key])
		assert(not menu.controls[key].disabled)
	for i in 30: await RenderingServer.frame_post_draw
	for level in 3:
		var expected := PackedFloat32Array()
		for i in keys.size():
			var value := (level + i) % 3
			menu.controls[keys[i]].choose(value)
			expected.append(value)
		for i in 8: await RenderingServer.frame_post_draw
		var effect = world.presentation.road_rt
		assert(effect.rtao and effect.ao_quality==2 and not world.presentation.env.ssao_enabled)
		assert(effect and not effect.failed and effect.gi and effect.shadows and effect.reflections)
		for beam in world.view.beams: assert(beam.shadow_enabled, "RT must preserve direct headlight occlusion")
		RenderingServer.call_on_render_thread(read_frame.bind(effect))
		var frame: PackedFloat32Array = await frame_read
		assert(frame.size()*4 == effect.FRAME_BYTES and frame.slice(64,67) == expected)
		print("PASS GPU quality ",expected)
	var out := OS.get_environment("RT_OUT")
	if not out.is_empty():
		menu.open()
		for section in [0,1]:
			menu._section(section)
			await process_frame
			var last_key := "fov" if section == 0 else "rt_reflection_quality"
			menu.controls[last_key].grab_focus()
			for i in 25: await RenderingServer.frame_post_draw
			menu.scroll.scroll_vertical = 0 if section==0 else int(menu.controls.rt_master.get_parent().position.y)-40
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(out.path_join("menu-%d.png" % section))
	var saved := ConfigFile.new()
	var result := saved.parse(menu._config().encode_to_text())
	assert(result == OK)
	menu._reset_state()
	menu._restore(saved)
	assert(menu.state.rtao and menu.state.rtao_quality==2)
	menu._change(0,"rtao")
	assert(world.presentation.env.ssao_enabled and menu.controls.rtao_quality.disabled)
	for key in keys:
		assert(menu.state[key] == saved.get_value("lab",key))
		menu._change(0,menu.RT_PARENT[key])
		assert(menu.controls[key].disabled)
	for beam in world.view.beams: assert(beam.shadow_enabled)
	print("PASS RT quality restore")
	paused = false
	world.vehicle_audio.bind_vehicle(null)
	world.queue_free()
	await process_frame
	await process_frame
	quit()
