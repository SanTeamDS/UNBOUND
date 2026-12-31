extends SceneTree
## Verify the optimized passes on the active gameplay host.
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
	print(("PASS " if ok else "FAIL ") + label)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world = load("res://game/World.tscn").instantiate()
	root.add_child(world)
	for i in 30:
		await physics_frame
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	var menu = world.menu
	menu._profile(5 if forward else 2)
	menu.state.merge({"probe":1, "weather":0, "night":0}, true)
	menu._apply()
	var district = world.city.district
	var leaf: StandardMaterial3D = district.mat.leaf
	check(leaf.backlight_enabled and leaf.cull_mode == BaseMaterial3D.CULL_DISABLED, "Two-sided leaf backlighting")
	var card: QuadMesh = district.geometry.spray
	var scale := Vector2(leaf.uv1_scale.x, leaf.uv1_scale.y)
	var offset := Vector2(leaf.uv1_offset.x, leaf.uv1_offset.y)
	var pivot := Vector2(card.center_offset.x, -card.center_offset.y)
	check(scale.is_equal_approx(card.size) and (offset + scale * 0.5).is_equal_approx(Vector2.ONE * 0.5 + pivot), "Leaf pivot and UV crop agree")
	var main_mask: int = world.camera.cull_mask & world.player.camera.cull_mask
	var mirror_mask: int = world.mirrors.WORLD
	check(not district.detail_nodes.is_empty() and district.detail_nodes.all(
		func(node): return (node.layers & main_mask) != 0 and (node.layers & mirror_mask) == 0
	), "Fine detail stays in both main cameras only")
	for adapter in world.parking.cars.values():
		var shell: MeshInstance3D = adapter.body.get_node("VisualBody/Shell")
		var caster: MeshInstance3D = shell.get_node("ShellShadow")
		check(caster.mesh == shell.mesh.get_meta("parking_depth") and caster.lod_bias < shell.lod_bias and
			caster.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY and
			shell.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Single grouped shadow caster " + adapter.body.name)
		var count := 0
		var glass := false
		var simplified := false
		for surface in caster.mesh.call("_get_surfaces"):
			var lods: Array = surface.get("lods",[])
			check(lods.size() <= 2, "At most one shadow LOD per surface")
			if lods.size() == 2:
				simplified = true
				check(lods[1].size() < surface.index_data.size(), "Reduced shadow index buffer")
				var indices: PackedByteArray = lods[1]
				var wide: bool = surface.vertex_count > 65536
				var next := 0
				var compact := true
				for byte_offset in range(0, indices.size(), 4 if wide else 2):
					var index := indices.decode_u32(byte_offset) if wide else indices.decode_u16(byte_offset)
					if index > next:
						compact = false
						break
					if index == next:
						next += 1
				check(compact and next <= surface.vertex_count, "Shadow LOD uses a dense prefix")
		check(simplified, "Imported shadow LOD " + adapter.body.name)
		for i in shell.mesh.get_surface_count():
			count += shell.mesh.surface_get_array_index_len(i)
		for i in caster.mesh.get_surface_count():
			count -= caster.mesh.surface_get_array_index_len(i)
			var material := caster.get_active_material(i) as ShaderMaterial
			if material and material.shader == preload("res://vehicles/unbound/view/glass_shadow.gdshader"):
				glass = true
		check(adapter.view._glass.next_pass == null, "No shadow pass on visible parked glass")
		check(count == 0 and glass and caster.mesh.get_surface_count() < shell.mesh.get_surface_count(),
				"All triangles and glass retained " + adapter.body.name)
	var probe = world.get_node_or_null("LocalReflection")
	if forward and probe:
		probe._process(1.0)
		var start: Vector3 = probe.global_position
		for i in 5:
			world.apply_weather()
			probe._process(1.0)
		check(probe.global_position == start, "Repeated settings preserve the parked capture")
		menu.state.weather = 3
		world.apply_weather()
		probe._process(1.0)
		check(probe.global_position != start, "Storm invalidates the parked capture")
	else:
		check(not forward and probe == null, "Mobile uses sky reflections")
	world.vehicle_audio.bind_vehicle(null)
	world.queue_free()
	await process_frame
	quit(int(failures > 0))
