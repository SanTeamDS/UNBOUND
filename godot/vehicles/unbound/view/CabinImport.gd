@tool
extends EditorScenePostImport
## A second index selection for a forward-facing driver. Keep the packed
## vertices, surface order, bounds and LOD thresholds exactly as imported.
const REAR_Z := 0.66

func _post_import(scene: Node) -> Object:
	var part := scene.get_node_or_null("Cabin") as MeshInstance3D
	if not part or not part.mesh is ArrayMesh:
		return scene
	var mesh := part.mesh as ArrayMesh
	if not mesh.has_method("_get_surfaces") or not mesh.has_method("_set_surfaces"):
		return scene
	var surfaces: Array = mesh.call("_get_surfaces")
	for i in surfaces.size():
		var surface: Dictionary = surfaces[i]
		if (surface.primitive != Mesh.PRIMITIVE_TRIANGLES or surface.vertex_count > 65535
				or not surface.has("index_data")):
			return scene
		var vertices: PackedVector3Array = mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
		var base := _front(surface.index_data, vertices)
		if base.is_empty():
			return scene
		surface.index_data = base
		surface.index_count = base.size() >> 1
		var levels: Array = surface.get("lods", [])
		for k in range(1, levels.size(), 2):
			levels[k] = _front(levels[k], vertices)
			if levels[k].is_empty():
				return scene
	var front := ArrayMesh.new()
	front.call("_set_surfaces", surfaces)
	if front.get_surface_count() == mesh.get_surface_count():
		mesh.set_meta("driver_front", front)
		var bounds := mesh.get_aabb()
		var start := bounds.position
		start.z = REAR_Z
		mesh.set_meta("driver_rear_bounds", AABB(start, bounds.end - start))
	return scene

func _front(indices: PackedByteArray, points: PackedVector3Array) -> PackedByteArray:
	var result := PackedByteArray()
	result.resize(indices.size())
	var count := 0
	for k in range(0, indices.size(), 6):
		if (points[indices.decode_u16(k)].z >= REAR_Z
				and points[indices.decode_u16(k+2)].z >= REAR_Z
				and points[indices.decode_u16(k+4)].z >= REAR_Z):
			continue
		result.encode_u32(count, indices.decode_u32(k))
		result.encode_u16(count+4, indices.decode_u16(k+4))
		count += 6
	result.resize(count)
	return result
