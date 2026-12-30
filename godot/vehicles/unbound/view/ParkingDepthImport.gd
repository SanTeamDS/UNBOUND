@tool
extends EditorScenePostImport
## Bake position-only casters once, leaving the GLB and visible surfaces intact.
## Never combine glass with opaque geometry or different winding modes.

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
	for i in ids:
		var arrays := depth.surface_get_arrays(i)
		var offset := vertices.size()
		vertices.append_array(arrays[Mesh.ARRAY_VERTEX])
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for k in indices.size(): indices[k] += offset
		base.append_array(indices)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = base
	# The imported shadow mesh already carries authored LOD data on the visible
	# asset. Rebuilding those LOD index buffers here duplicates the caster's
	# memory and adds no useful silhouette quality for these distant vehicles.
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
