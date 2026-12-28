extends SceneTree
## Read-only, headless: exercises real skeleton/rest/bind data in isolation.
const BODY := preload("res://native_assets/native_body.scn")
const SOLVER := preload("res://game/player/native_articulation.gd")
var failures := PackedStringArray()
var cases := 0
var peak_offset := 0.0
var peak_axis_error := 0.0
var peak_roll := 0.0

func _initialize() -> void:
	call_deferred("_run")

func require(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
		printerr("FAIL: ", label)

func _run() -> void:
	var body := BODY.instantiate()
	root.add_child(body)
	var sk: Skeleton3D = body.get_node("GeneralSkeleton")
	var mesh_node: MeshInstance3D = sk.get_node("HumanM_BodyMesh")
	var original := mesh_node.mesh as ArrayMesh
	var solver := SOLVER.new()
	solver.configure(sk)
	require(mesh_node.mesh != original, "reference outfit is active")
	var original_raw: Array = original.get("_surfaces")
	var fitted_raw: Array = mesh_node.mesh.get("_surfaces")
	for si in original.get_surface_count():
		for key in ["format", "index_data", "index_count", "vertex_count", "skin_data", "attribute_data", "lods", "name"]:
			require(original_raw[si].get(key) == fitted_raw[si].get(key), "immutable " + str(si) + ":" + key)
		if si != 1:
			require(original_raw[si]["vertex_data"] == fitted_raw[si]["vertex_data"], "geometry unchanged " + str(si))
		else:
			var v0: PackedVector3Array = original.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
			var v1: PackedVector3Array = mesh_node.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
			var count_changed := 0
			var max_lift := 0.0
			for i in v0.size():
				var diff := v1[i] - v0[i]
				if diff.length() > 0.000015:
					count_changed += 1
				max_lift = maxf(max_lift, diff.y)
			print("FIT garment changed=", count_changed, "/", v0.size()," peak_lift_mm=", 1000.0 * max_lift)
			require(count_changed == 761 and max_lift > 0.095 and max_lift < 0.096, "real geometric fit")
		var mat := mesh_node.mesh.surface_get_material(si) as StandardMaterial3D
		if si < 3:
			require(mat.roughness_texture != null and mat.roughness_texture.get_width() > 0, "valid roughness image " + str(si))
	require(sk.get_bone_count() == 55 and solver._arms.size() == 4, "native hierarchy")
	var influenced := {}
	for name in ["LeftLowerArm", "LeftHand", "RightLowerArm", "RightHand"]:
		influenced[name] = 0
	var skin := mesh_node.skin
	var shared_weights := 0
	for s in mesh_node.mesh.get_surface_count():
		var a := mesh_node.mesh.surface_get_arrays(s)
		var bv: PackedInt32Array = a[Mesh.ARRAY_BONES]
		var bw: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var n := int(bv.size() / maxi(verts.size(), 1))
		require(n == 4, "four-influence surface " + str(s))
		var names := PackedStringArray()
		for b in skin.get_bind_count():
			var name := String(skin.get_bind_name(b))
			if name.is_empty() and skin.get_bind_bone(b) >= 0:
				name = sk.get_bone_name(skin.get_bind_bone(b))
			names.append(name)
		for v in verts.size():
			var lower := false
			var hand := false
			for i in n:
				var k := v * n + i
				if bw[k] < 0.03:
					continue
				var name := names[bv[k]]
				if influenced.has(name):
					influenced[name] = int(influenced[name]) + 1
					lower = lower or name.ends_with("LowerArm")
					hand = hand or name.ends_with("Hand")
			if lower and hand:
				shared_weights += 1
		var m := mesh_node.get_active_material(s) as BaseMaterial3D
		if m:
			print("SURFACE ", s, " ", m.resource_name, " verts=", verts.size(), " rough=", m.roughness, " tex=", m.albedo_texture.resource_path if m.albedo_texture else "")
	for name in influenced:
		require(int(influenced[name]) > 0, "skin deforms via " + str(name))
	require(shared_weights > 0, "wrist seam uses blended influences")
	for side in ["Left", "Right"]:
		var forearm := sk.find_bone(side + "LowerArm")
		var hand := sk.find_bone(side + "Hand")
		var descendants: Array[int] = [hand]
		var cursor := 0
		while cursor < descendants.size():
			for b in sk.get_bone_children(descendants[cursor]):
				descendants.append(b)
			cursor += 1
		sk.reset_bone_poses()
		var rest := sk.get_bone_pose_rotation(hand)
		var axis := sk.get_bone_pose_position(hand).normalized()
		var side_axis := axis.cross(Vector3.UP)
		if side_axis.length_squared() < 0.01:
			side_axis = axis.cross(Vector3.RIGHT)
		side_axis = side_axis.normalized()
		for deg in [-180, -179, -150, -120, -85, -30, -10, -5, 0, 5, 10, 30, 85, 120, 150, 179, 180]:
			for bend_deg in [0, 25, 65, 179]:
				sk.reset_bone_poses()
				var q := Quaternion(side_axis, deg_to_rad(bend_deg)) * Quaternion(axis, deg_to_rad(deg)) * rest
				sk.set_bone_pose_rotation(hand, q)
				sk.force_update_all_bone_transforms()
				var before_elbow := sk.get_bone_pose_rotation(forearm)
				var before: Array[Transform3D] = []
				for b in descendants:
					before.append(sk.get_bone_global_pose(b))
				solver.apply(sk)
				sk.force_update_all_bone_transforms()
				var roll := rad_to_deg(before_elbow.angle_to(sk.get_bone_pose_rotation(forearm)))
				peak_roll = maxf(peak_roll, roll)
				require(roll < 32.05, "bounded roll")
				if absi(deg) <= 10 or absi(deg) == 180:
					require(roll < 0.06, "no rest change / antipode snap")
				if absi(deg) >= 85 and absi(deg) <= 120 and bend_deg < 90:
					require(roll > 20.0, "real roll is redistributed " + side + " " + str(deg))
				for j in descendants.size():
					var now := sk.get_bone_global_pose(descendants[j])
					peak_offset = maxf(peak_offset, now.origin.distance_to(before[j].origin))
					for k in 3:
						peak_axis_error = maxf(peak_axis_error, now.basis[k].distance_to(before[j].basis[k]))
				cases += 1
		sk.reset_bone_poses()
		sk.set_bone_pose_scale(forearm, Vector3(1,1.05,1))
		sk.set_bone_pose_rotation(hand, Quaternion(axis, 1.5) * rest)
		var elbow_before_guard := sk.get_bone_pose_rotation(forearm)
		solver.apply(sk)
		require(elbow_before_guard.is_equal_approx(sk.get_bone_pose_rotation(forearm)), "scale guard")
	require(peak_offset < 0.00005 and peak_axis_error < 0.00005, "hand + fingers retain world matrices")
	print("ARTICULATION cases=", cases, " peak_hand_position_mm=", peak_offset * 1000.0, " peak_basis_error=", peak_axis_error, " peak_forearm_roll_deg=", peak_roll, " weighted_vertices=", influenced, " seam_vertices=", shared_weights, " failures=", failures.size())
	body.free()
	quit(0 if failures.is_empty() else 1)

