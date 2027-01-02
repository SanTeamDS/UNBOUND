extends SceneTree
## Add -- --capture-layout for exact pose comparison with the dummy renderer.

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var city := preload("res://game/world/native_test_world.gd").new()
	var camera := Camera3D.new()
	root.add_child(camera)
	root.add_child(city)
	city.setup(camera)
	var district = city.district
	var sources := {}
	var shadows := {}
	var source_count := 0
	var shadow_count := 0
	var visible_batches := 0
	var depth_batches := 0
	var valid := true
	var capture := "--capture-layout" in OS.get_cmdline_user_args()
	for node in district.get_children():
		if not node is MultiMeshInstance3D:
			continue
		var mm: MultiMesh = node.multimesh
		var depth: bool = node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		if depth:
			depth_batches += 1
			shadow_count += mm.instance_count
			valid = valid and not district.reflection_batches.has(node) and node.layers == 1
		elif district.reflection_batches.has(node) and mm.mesh in [district.geometry.box, district.geometry.tube]:
			# Mobile draws road lines with boxes. They keep their own shadow pass.
			var material: String = district.reflection_batches[node]
			if material not in district.SHARED_DEPTH:
				valid = valid and node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				continue
			visible_batches += 1
			source_count += mm.instance_count
			valid = valid and node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			continue
		if capture:
			var bank := shadows if depth else sources
			if not bank.has(mm.mesh):
				bank[mm.mesh] = {}
			var counts: Dictionary = bank[mm.mesh]
			var poses: Array = node.get_meta("qa_cpu_layout")
			valid = valid and poses.size() == mm.instance_count
			for pose in poses:
				counts[pose] = counts.get(pose, 0) + 1
	valid = valid and source_count > 0 and source_count == shadow_count and depth_batches < visible_batches
	if capture:
		valid = valid and sources == shadows
	var children: int = district.get_child_count()
	for level in [0, 2, 1]:
		district.set_detail_level(level)
		district.apply_weather_state(level != 0, float(level > 0), float(level > 0))
		await process_frame
		valid = valid and district.get_child_count() == children
	print("DISTRICT_SHADOW valid=",valid," layout=",capture," instances=",source_count,"/",shadow_count,
			" batches=",visible_batches,"/",depth_batches)
	city.queue_free()
	camera.queue_free()
	await process_frame
	quit(0 if valid else 1)
