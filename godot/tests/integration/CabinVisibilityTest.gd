extends SceneTree
## Every submitted triangle must be identical at every imported LOD.
## Only triangles contained in the tested rear box may be omitted.

func _initialize() -> void:
	_run.call_deferred()

func _subset(full: PackedByteArray, front: PackedByteArray, points: PackedVector3Array, bounds: AABB) -> bool:
	var cursor := 0
	for k in range(0, full.size(), 6):
		if (cursor < front.size() and full.decode_u32(k) == front.decode_u32(cursor)
				and full.decode_u16(k+4) == front.decode_u16(cursor+4)):
			cursor += 6
			continue
		for offset in [0, 2, 4]:
			if not bounds.has_point(points[full.decode_u16(k+offset)]):
				return false
	return cursor == front.size()

func _geometry(cockpit: Node) -> bool:
	var mesh: ArrayMesh = cockpit._full
	var front: ArrayMesh = cockpit._front
	if not mesh or not front or mesh.get_surface_count() != front.get_surface_count():
		return false
	var bounds: AABB = cockpit._rear.grow(0.00001)
	var before: Array = mesh.call("_get_surfaces")
	var after: Array = front.call("_get_surfaces")
	var skipped := 0
	for i in before.size():
		var a: Dictionary = before[i]
		var b: Dictionary = after[i]
		var points: PackedVector3Array = mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
		if a.vertex_data != b.vertex_data or a.material != b.material or a.aabb != b.aabb:
			return false
		if not _subset(a.index_data, b.index_data, points, bounds):
			return false
		skipped += (a.index_count - b.index_count) / 3
		var levels: Array = a.get("lods", [])
		var clipped: Array = b.get("lods", [])
		if levels.size() != clipped.size():
			return false
		for k in range(0, levels.size(), 2):
			if levels[k] != clipped[k] or not _subset(levels[k+1], clipped[k+1], points, bounds):
				return false
	print("Cabin triangles behind driver ", skipped)
	return skipped > 0

func _run() -> void:
	var city = load("res://game/stress/CityStress.tscn").instantiate()
	root.add_child(city)
	city._neutral()
	for i in 12: await process_frame
	var cockpit = city.view.cockpit
	var ok := _geometry(cockpit)
	city.set_view(city.rig.CABIN)
	for angle in [0.0, 1.5, 3.14, 0.0]:
		city.orbit = Vector2(angle, 0.0)
		for i in 3: await process_frame
		var expected: Mesh = cockpit._front if angle == 0.0 else cockpit._full
		ok = ok and cockpit._cabin.mesh == expected and cockpit.instruments.visible
		for i in cockpit.finishes[cockpit._cabin]:
			ok = ok and cockpit._cabin.get_active_material(i) == cockpit.finishes[cockpit._cabin][i]
	city.set_view(city.rig.CLOSE)
	for i in 3: await process_frame
	ok = ok and cockpit._cabin.mesh == cockpit._full and not cockpit.instruments.visible
	print("CABIN_VISIBILITY ", ok)
	city.vehicle_audio.bind_vehicle(null)
	city.queue_free()
	for i in 4: await process_frame
	quit(0 if ok else 1)
