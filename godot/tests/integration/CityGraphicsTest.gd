extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1

func run() -> void:
	var world = load("res://game/World.tscn").instantiate()
	root.add_child(world)
	# Keep the idle loop out of this fixed-FPS graphics-only test.
	world.vehicle_audio.bind_vehicle(null)
	for i in 12: await physics_frame
	var renderer := RenderingServer.get_current_rendering_method()
	var forward := renderer == "forward_plus"
	var env: Environment = world.get_node("World").environment
	var sky: ShaderMaterial = env.sky.sky_material
	check(world.get_node("Night").sky == sky and sky.get_shader_parameter("hemisphere") is Texture2D, "shared HDR sky")
	# The hidden native mesh still drives contacts. Inspect the visible rig.
	var rig = world.player.rig
	var display: Node = rig.body.get_node_or_null("DenimDisplay")
	var meshes := display.find_children("*", "MeshInstance3D", true, false) if display else [rig.character_mesh]
	var found := 0
	for mesh: MeshInstance3D in meshes:
		if not mesh.is_visible_in_tree() or not mesh.mesh: continue
		for i in mesh.mesh.get_surface_count():
			var mat := mesh.get_active_material(i) as StandardMaterial3D
			if not mat: continue
			var skin := mat.resource_name == "Skin" or (mat.albedo_texture != null and mat.albedo_texture.resource_path.ends_with("/skin.webp"))
			if skin: found += 1
			var source := mesh.mesh.surface_get_material(i) as StandardMaterial3D
			if display and source and source.resource_name in ["Skin", "Check", "Navy"]:
				check(mat != source and mat.normal_enabled and mat.normal_texture != null and mat.roughness_texture != null, "Detail maps " + mesh.name)
				check(mat.albedo_texture == source.albedo_texture, "Original albedo " + mesh.name)
			if source and source.normal_texture:
				check(mat.normal_texture == source.normal_texture, "Preserve authored normals " + mesh.name)
			check(mat.subsurf_scatter_enabled == (forward and skin), "SSS %s surface %d (%s)" % [mesh.name,i,mat.resource_name])
	check(found > 0, "skin identified")
	var district = world.city.district
	check((district.road_paint != null) == forward, "Paint renderer path")
	if forward:
		var count := 0
		for node in district.get_children():
			if node is MultiMeshInstance3D and node.material_override == district.road_paint:
				count += node.multimesh.instance_count
				check(node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Shadow-free markings")
		check(count == 29, "Seven center dashes, eight side dashes and two crossings")
		var previous: int = district.detail
		for level in [0,1,2,previous]:
			district.set_detail_level(level)
			check(district.road_paint.get_shader_parameter("detailed") == (level == 2), "Paint detail %d" % level)
	for key in ["asphalt","setts","brick","cast"]:
		var m: StandardMaterial3D = world.city.district.mat[key]
		check(m.normal_texture != null and m.roughness_texture != null, key + " PBR")
	var output := OS.get_environment("UNBOUND_GRAPHICS_CAPTURE") if DisplayServer.get_name() != "headless" else ""
	var witness := Camera3D.new()
	world.add_child(witness)
	if not output.is_empty():
		world.hud.get_parent().hide()
		world.controls.hide()
		witness.fov = 68
		witness.make_current()
	for mode in [[0,0],[3,0],[1,2],[0,3],[2,0],[1,3]]:
		world.menu.state.night = mode[0]
		world.menu.state.weather = mode[1]
		world.menu.state.fog = int(forward)
		world.menu._apply()
		if forward:
			check(is_equal_approx(district.road_paint.get_shader_parameter("wetness"),world.road_water), "Paint follows road")
		check(env.volumetric_fog_enabled == forward, "fog " + renderer)
		if forward:
			check(world.get_node("Sun").light_volumetric_fog_energy > 1.0, "sun scattering")
			check(not world.view.beams.is_empty() and world.view.beams[0].light_volumetric_fog_energy > 1.0, "beam scattering")
		check(is_equal_approx(sky.get_shader_parameter("cloud_cover"),world.Weather.AIR[mode[1]].x), "cloud cover")
		if not output.is_empty():
			witness.position = Vector3(6, 2.3, 10)
			witness.look_at(witness.position + (Vector3(-1,0.42,0.42) if mode[0] == 0 else Vector3(-0.15,0.22,-1)))
			if mode == [1,3]:
				witness.position = Vector3(12, 1.15, 8.5)
				witness.look_at(Vector3(4, 1.2, 12))
			for i in 16: await process_frame
			await RenderingServer.frame_post_draw
			var file := output.path_join("%s_%s_%s.png" % [renderer,mode[0],mode[1]])
			check(root.get_texture().get_image().save_png(file) == OK, file)
	world.menu.state.fog = 0
	world.menu._apply()
	check(not env.volumetric_fog_enabled,"fog switch")
	world.queue_free()
	await process_frame
	quit(int(failures > 0))
