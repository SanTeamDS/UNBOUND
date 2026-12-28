extends SceneTree
## Local developer mode only. Exports static ORIGINAL CC0 mesh positions and UVs
## for software turnaround/painting; no animation, rig, skin bind or source pack.
## Never run automatically. Set UNBOUND_CHARACTER_PROBE to an absolute temporary file.
const BODY := preload("res://native_assets/native_body.scn")
func _initialize() -> void:
	call_deferred("_capture")

func _capture() -> void:
	var path := OS.get_environment("UNBOUND_CHARACTER_PROBE")
	if path.is_empty():
		printerr("No output destination specified")
		quit(2)
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if not f:
		printerr("Could not write ", path)
		quit(3)
		return
	var body := BODY.instantiate()
	root.add_child(body)
	var sk: Skeleton3D = body.get_node("GeneralSkeleton")
	var node: MeshInstance3D = sk.get_node("HumanM_BodyMesh")
	var posed := OS.get_environment("UNBOUND_POSE_PREVIEW") == "idle"
	var binds: Array[Transform3D] = []
	if posed:
		var gait = preload("res://game/player/native_gait.gd").new()
		gait.configure(sk, load("res://native_assets/kevin_ground_native.res"))
		var sample: Dictionary = gait.sample(0.25, Vector3.ZERO)
		print("IDLE sample ", sample.get("clip"), " ", sample.get("weights"))
		gait.apply(sk, sample)
		var solver = preload("res://game/player/native_articulation.gd").new()
		if OS.get_environment("UNBOUND_PREVIEW_BASELINE") != "1":
			solver.configure(sk)
			solver.apply(sk)
		sk.force_update_all_bone_transforms()
		var wrist := sk.get_bone_global_pose(sk.find_bone("RightHand")).origin
		print("IDLE sampled wrist ", wrist, ", bind ",sk.get_bone_global_rest(sk.find_bone("RightHand")).origin)
		if absf(wrist.x)>0.57:
			printerr("Export refused: arm is still extended, not gameplay idle")
			quit(4)
			return
		for b in node.skin.get_bind_count():
			var idx := sk.find_bone(node.skin.get_bind_name(b))
			if idx < 0:
				idx = node.skin.get_bind_bone(b)
			binds.append(sk.get_bone_global_pose(idx) * node.skin.get_bind_pose(b))
	f.store_32(node.mesh.get_surface_count())
	for s in node.mesh.get_surface_count():
		var a := node.mesh.surface_get_arrays(s)
		var m := node.get_active_material(s) as BaseMaterial3D
		f.store_pascal_string(m.albedo_texture.resource_path if m and m.albedo_texture else "")
		var vertices: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		if posed:
			var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
			var slots := int(weights.size() / vertices.size())
			for i in vertices.size():
				var p := Vector3.ZERO
				var n := Vector3.ZERO
				for j in slots:
					var k := i * slots + j
					var w := weights[k]
					if w <= 0.00001:
						continue
					var t := binds[bones[k]]
					p += (t * vertices[i]) * w
					n += (t.basis * normals[i]) * w
				vertices[i] = p
				normals[i] = n.normalized()
		var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
		var ids: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		for block in [vertices.to_byte_array(), normals.to_byte_array(), uv.to_byte_array(), ids.to_byte_array()]:
			f.store_32(block.size())
			f.store_buffer(block)
	print("VISUAL PROBE: static unskinned CC0 mesh/UV, ", f.get_position(), " bytes.")
	f.close()
	body.free()
	quit()

