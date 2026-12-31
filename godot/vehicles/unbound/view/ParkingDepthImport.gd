@tool
extends EditorScenePostImport
## Bake position-only casters once, leaving the GLB and visible surfaces intact.
## Never combine glass with opaque geometry or different winding modes.
const SHADOW_LOD_ERROR := 0.016

func _post_import(scene: Node) -> Object:
	var shell := scene.get_node_or_null("Shell") as MeshInstance3D
	if not shell or not shell.mesh is ArrayMesh: return scene
	var source := shell.mesh as ArrayMesh
	var depth := source.shadow_mesh
	if not depth or not depth.has_method("_get_surfaces"): return scene
	var raw: Array = depth.call("_get_surfaces")
	if raw.size() != source.get_surface_count(): return scene
	var groups := {}
	var sizes := {}
	var sources := PackedInt32Array()
	for i in raw.size():
		var mat := source.surface_get_material(i) as StandardMaterial3D
		if not mat or raw[i].primitive != Mesh.PRIMITIVE_TRIANGLES: return scene
		# Glass and optics keep their own live pass. Interior and paint
		# overrides in VehicleView use the default back-face culling.
		var mode := str(mat.cull_mode)
		if mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or mat.resource_name == "Sport_Automotive_Glass":
			mode += "/" + mat.resource_name
		# Keep 16-bit index buffers where possible.
		var bucket := 0
		while sizes.has(mode+":"+str(bucket)) and sizes[mode+":"+str(bucket)] + raw[i].vertex_count > 65535:
			bucket += 1
		mode += ":" + str(bucket)
		sizes[mode] = sizes.get(mode,0) + raw[i].vertex_count
		if not groups.has(mode): groups[mode] = []
		groups[mode].append(i)
	var result := ArrayMesh.new()
	for mode in groups:
		_merge(result,depth,raw,groups[mode])
		sources.append(groups[mode][0] if "/" in mode else -1)
		var material := StandardMaterial3D.new()
		material.cull_mode = int(mode.get_slice(":",0).get_slice("/",0))
		result.surface_set_material(result.get_surface_count()-1,material)
	source.set_meta("parking_depth",result)
	source.set_meta("parking_sources",sources)
	print("Parking depth ",source.get_surface_count()," -> ",result.get_surface_count())
	return scene

func _merge(result: ArrayMesh, depth: ArrayMesh, raw: Array, ids: Array) -> void:
	var vertices := PackedVector3Array()
	var base := PackedInt32Array()
	var reduced := PackedInt32Array()
	for i in ids:
		var arrays := depth.surface_get_arrays(i)
		var offset := vertices.size()
		vertices.append_array(arrays[Mesh.ARRAY_VERTEX])
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for k in indices.size(): indices[k] += offset
		base.append_array(indices)
		# Use at most one authored LOD per piece. Keep the original indices
		# if the mesh has no level within the allowed geometric error.
		var lods: Array = raw[i].get("lods",[])
		var best := -1
		for j in range(0,lods.size(),2):
			if lods[j] <= SHADOW_LOD_ERROR and (best < 0 or lods[j] > lods[best]):
				best = j
		if best < 0:
			reduced.append_array(indices)
			continue
		var bytes: PackedByteArray = lods[best+1]
		var wide: bool = raw[i].vertex_count > 65536
		var count := bytes.size() >> (2 if wide else 1)
		for k in count:
			reduced.append(offset + (bytes.decode_u32(4*k) if wide else bytes.decode_u16(2*k)))
	# Pack the vertices referenced by the distant shadow level first.
	# Both levels retain their original triangle order, winding and positions.
	var remap := PackedInt32Array()
	remap.resize(vertices.size())
	remap.fill(-1)
	var packed := PackedVector3Array()
	var positions := {}
	if reduced.size() < base.size():
		_reindex(reduced, vertices, remap, packed, positions)
	_reindex(base, vertices, remap, packed, positions)
	print("Parking shadow vertices ",vertices.size()," -> ",packed.size())
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = packed
	arrays[Mesh.ARRAY_INDEX] = base
	var levels := {}
	if reduced.size() < base.size():
		levels[SHADOW_LOD_ERROR] = reduced
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],levels)

func _reindex(indices: PackedInt32Array, vertices: PackedVector3Array,
		remap: PackedInt32Array, packed: PackedVector3Array, positions: Dictionary) -> void:
	for i in indices.size():
		var old := indices[i]
		if remap[old] < 0:
			var point := vertices[old]
			if not positions.has(point):
				positions[point] = packed.size()
				packed.append(point)
			remap[old] = positions[point]
		indices[i] = remap[old]
