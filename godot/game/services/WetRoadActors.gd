extends RefCounted
## Main thread reads the live scene. Only immutable snapshots cross to the renderer.
var parts: Array[Node3D] = []
var skeleton: Skeleton3D
var bind_ids := PackedInt32Array()
var binds: Array[Transform3D] = []
var skin_data := PackedByteArray()
var corner_count := 0
var _vertex_count := 0
var instances: Array[RDAccelerationStructureInstance] = []
var first_shape := 0
var tlas: RID
var _lock := Mutex.new()
var _poses: Array[Transform3D] = []
var _visible := PackedByteArray()
var _bones := PackedByteArray()
var _built_bones := PackedByteArray()
var _skin_pipeline: RID
var _skin_set: RID
var _palette: RID
var _human: RID
var _reflective_parts := 0
var vehicle_count := 0
var finish_offsets := PackedInt32Array()
var finish_ranges := PackedColorArray()
var finish_data := PackedByteArray()

func capture(stage: Node, meshes: Array[PackedVector3Array], colors: PackedColorArray) -> void:
	first_shape = meshes.size()
	for car: Node in [stage.car, stage.parking.cars.Hatch.body, stage.parking.cars.Offroad.body]:
		var shell := car.get_node("VisualBody/Shell") as MeshInstance3D
		var paint := Color("bd4224")
		if car.spec == stage.parking.cars.Hatch.body.spec: paint = Color("273e76")
		if car.spec == stage.parking.cars.Offroad.body.spec: paint = Color("335446")
		_add_part(shell, paint, meshes, colors)
		var door := shell.get_node_or_null("DoorLeftPivot/DoorLeftShell") as MeshInstance3D
		if door: _add_part(door, paint, meshes, colors)
		for wheel in ["FL","FR","RL","RR"]:
			_add_part(car.get_node("Wheel%s/Rim%s" % [wheel,wheel]), Color("28282b"), meshes, colors)
	vehicle_count = parts.size()
	for i in vehicle_count:
		_capture_finish(parts[i] as MeshInstance3D)
	# Previously static fittings still participate in glossy reflections.
	# Bake each compound once in body space. Only one pose per body per frame.
	for prop in stage.city.district.get_children():
		if not (prop.is_in_group("district_breakaway_lamp") or prop.is_in_group("district_loose_prop")): continue
		var faces := PackedVector3Array()
		var tint := Color.BLACK
		for part in prop.get_children():
			if not part is MultiMeshInstance3D or part.get_meta("rank", 0) != 0: continue
			var batch: MultiMesh = part.multimesh
			var source := batch.mesh.get_faces()
			if faces.is_empty():
				var material := part.material_override as StandardMaterial3D
				if material: tint = material.albedo_color
				if batch.use_colors: tint = batch.get_instance_color(0)
			for i in batch.instance_count:
				var pose: Transform3D = part.transform * batch.get_instance_transform(i)
				faces.append_array(pose * source)
		if not faces.is_empty():
			parts.append(prop)
			meshes.append(faces)
			_add_instance(tint, colors)
	_reflective_parts = parts.size()
	for prop in stage.city.district.get_children():
		if not prop.is_in_group("district_loose_prop"): continue
		for part in prop.get_children():
			if part is MeshInstance3D:
				_add_part(part, Color.BLACK, meshes, colors)
	var display: Node = stage.player.rig.body.get_node_or_null("DenimDisplay")
	if not display: return
	skeleton = display.skeleton
	var vertices := PackedVector3Array()
	var joints := PackedInt32Array()
	var weights := PackedFloat32Array()
	var indices := PackedInt32Array()
	for part: MeshInstance3D in display.find_children("*", "MeshInstance3D", true, false):
		if not part.skin or not part.visible: continue
		if binds.is_empty():
			for i in part.skin.get_bind_count():
				var bone := skeleton.find_bone(part.skin.get_bind_name(i))
				if bone < 0: bone = part.skin.get_bind_bone(i)
				bind_ids.append(bone)
				binds.append(part.skin.get_bind_pose(i))
		for surface in part.mesh.get_surface_count():
			var arrays := part.mesh.surface_get_arrays(surface)
			var offset := vertices.size()
			var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for i in ids.size(): ids[i] += offset
			indices.append_array(ids)
			vertices.append_array(arrays[Mesh.ARRAY_VERTEX])
			joints.append_array(arrays[Mesh.ARRAY_BONES])
			weights.append_array(arrays[Mesh.ARRAY_WEIGHTS])
	# Denim uses four weights per vertex and one shared skin on all surfaces.
	if indices.is_empty() or joints.size() != vertices.size() * 4: return
	corner_count = indices.size()
	_vertex_count = vertices.size()
	skin_data = vertices.to_byte_array()
	skin_data.append_array(joints.to_byte_array())
	skin_data.append_array(weights.to_byte_array())
	skin_data.append_array(indices.to_byte_array())
	_add_instance(Color("66544a"), colors)

# Preserve BLAS primitive order without expanding indexed normals on the CPU.
func _capture_finish(part: MeshInstance3D) -> void:
	finish_offsets.append(finish_ranges.size())
	var mesh := part.mesh
	var corner := 0
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i)
		var key := mat.resource_name if mat else ""
		var rough := 0.0
		if key in ["Sport_Paint","HD_M_Paint"]: rough = 0.16
		elif key in ["Sport_Automotive_Glass","HD_M_Clear_automotive_glass"]: rough = 0.075
		elif key in ["Sport_Steel","TrailSilver","HD_M_Lock_stainless_steel"]: rough = 0.23
		elif mat is StandardMaterial3D and mat.metallic >= 0.5: rough = clampf(mat.roughness,0.23,0.48)
		var arrays := mesh.surface_get_arrays(i)
		var indices = arrays[Mesh.ARRAY_INDEX]
		var count: int = indices.size() if indices != null else arrays[Mesh.ARRAY_VERTEX].size()
		if rough > 0.0:
			var normals = arrays[Mesh.ARRAY_NORMAL]
			if normals != null:
				var index_offset := -1
				if indices != null:
					index_offset = finish_data.size() >> 2
					finish_data.append_array(indices.to_byte_array())
				var normal_offset := finish_data.size() >> 2
				finish_data.append_array(normals.to_byte_array())
				finish_ranges.append(Color(corner,corner+count,rough,index_offset))
				finish_ranges.append(Color(normal_offset,0,0,0))
		corner += count

func _add_part(part: MeshInstance3D, tint: Color, meshes: Array[PackedVector3Array], colors: PackedColorArray) -> void:
	parts.append(part)
	meshes.append(part.mesh.get_faces())
	_add_instance(tint, colors)

func _add_instance(tint: Color, colors: PackedColorArray) -> void:
	var item := RDAccelerationStructureInstance.new()
	item.hit_sbt_range = 1
	item.id = colors.size()
	instances.append(item)
	tint = tint.srgb_to_linear()
	tint.a = 0.0
	colors.append(tint)

func snapshot() -> void:
	var poses: Array[Transform3D] = []
	var visibility := PackedByteArray()
	for i in parts.size():
		var part := parts[i]
		poses.append(part.get_global_transform_interpolated())
		var mask := 1 if i < _reflective_parts else 2
		if i < vehicle_count: mask |= 8
		visibility.append(mask if part.is_visible_in_tree() else 0)
	var palette := PackedFloat32Array()
	if corner_count:
		poses.append(skeleton.get_global_transform_interpolated())
		visibility.append(int(skeleton.is_visible_in_tree()))
		for i in binds.size():
			var pose := skeleton.get_bone_global_pose(bind_ids[i]) * binds[i]
			for axis in 3:
				palette.append_array([pose.basis.x[axis], pose.basis.y[axis], pose.basis.z[axis], pose.origin[axis]])
	_lock.lock()
	_poses = poses
	_visible = visibility
	_bones = palette.to_byte_array()
	_lock.unlock()

func prepare(rd: RenderingDevice, shapes: Array[RID], own: Callable) -> bool:
	_built_bones = PackedByteArray()
	for i in parts.size(): instances[i].blas = shapes[first_shape + i]
	if corner_count:
		var source := RDShaderSource.new()
		source.source_compute = SKIN
		var code := rd.shader_compile_spirv_from_source(source)
		if not code.compile_error_compute.is_empty():
			push_error(code.compile_error_compute)
			return false
		var shader: RID = own.call(rd.shader_create_from_spirv(code))
		_skin_pipeline = rd.compute_pipeline_create(shader)
		var input: RID = own.call(rd.storage_buffer_create(skin_data.size(), skin_data))
		skin_data.clear()
		_palette = own.call(rd.storage_buffer_create(binds.size() * 48))
		var output: RID = own.call(rd.vertex_buffer_create(corner_count * 12, PackedByteArray(),
			RenderingDevice.BUFFER_CREATION_AS_STORAGE_BIT | RenderingDevice.BUFFER_CREATION_ACCELERATION_STRUCTURE_BUILD_INPUT_READ_ONLY_BIT))
		var uniforms: Array[RDUniform] = []
		for buffer: RID in [input, _palette, output]:
			var u := RDUniform.new()
			u.binding = uniforms.size()
			u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
			u.add_id(buffer)
			uniforms.append(u)
		_skin_set = UniformSetCacheRD.get_cache(shader, 0, uniforms)
		if not _skin_set.is_valid() or not _skin_pipeline.is_valid(): return false
		var geometry := RDAccelerationStructureGeometry.new()
		geometry.vertex_format = RenderingDevice.DATA_FORMAT_R32G32B32_SFLOAT
		geometry.vertex_stride = 12
		geometry.vertex_count = corner_count
		geometry.flags = RenderingDevice.ACCELERATION_STRUCTURE_GEOMETRY_OPAQUE_BIT
		geometry.vertex_buffer = output
		_human = own.call(rd.blas_create([geometry], RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_BUILD_BIT))
		if not _human.is_valid(): return false
		instances.back().blas = _human
	tlas = own.call(rd.tlas_create(instances.size(), RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_BUILD_BIT))
	return tlas.is_valid()

func update(rd: RenderingDevice) -> bool:
	_lock.lock()
	var poses := _poses
	var visibility := _visible
	var bones := _bones
	_lock.unlock()
	for i in instances.size():
		instances[i].transform = poses[i]
		instances[i].mask = visibility[i]
	# Rigid motion still updates the TLAS below. Skin only on a pose change.
	if corner_count and (_built_bones.is_empty() or bones != _built_bones):
		rd.buffer_update(_palette, 0, bones.size(), bones)
		var cmd := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(cmd, _skin_pipeline)
		rd.compute_list_bind_uniform_set(cmd, _skin_set, 0)
		rd.compute_list_set_push_constant(cmd, PackedInt32Array([corner_count, _vertex_count]).to_byte_array(), 8)
		rd.compute_list_dispatch(cmd, ceili(corner_count / 64.0), 1, 1)
		rd.compute_list_end()
		if rd.blas_build(_human) != OK: return false
		_built_bones = bones
	return rd.tlas_build(tlas, instances) == OK

const SKIN := """
#version 450
layout(local_size_x=64) in;
layout(push_constant, std430) uniform Sizes { int count; int vertices; };
layout(set=0,binding=0,std430) readonly buffer Mesh { uint data[]; };
layout(set=0,binding=1,std430) readonly buffer Bones { vec4 rows[]; };
layout(set=0,binding=2,std430) writeonly buffer OutputMesh { float corners[]; };
void main() {
	int corner = int(gl_GlobalInvocationID.x);
	if (corner >= count) return;
	int v = int(data[vertices * 11 + corner]);
	vec4 pos = vec4(uintBitsToFloat(uvec3(data[v*3], data[v*3+1], data[v*3+2])), 1.0);
	vec3 result = vec3(0.0);
	for (int i = 0; i < 4; ++i) {
		float weight = uintBitsToFloat(data[vertices*7 + v*4 + i]);
		if (weight == 0.0) continue;
		int row = int(data[vertices*3 + v*4 + i]) * 3;
		result += weight * vec3(dot(rows[row], pos), dot(rows[row+1], pos), dot(rows[row+2], pos));
	}
	for (int i = 0; i < 3; ++i) corners[corner*3+i] = result[i];
}
"""
