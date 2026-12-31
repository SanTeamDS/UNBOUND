extends SceneTree
## Validate the actual World display after the player and vehicle have posed the driver.
var host
var display
var driver: Skeleton3D
var target: Skeleton3D
var failed := false

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	failed = failed or not ok

func frames(count: int) -> void:
	for i in count:
		await process_frame

func sole_height(boots: MeshInstance3D) -> float:
	var transforms: Array[Transform3D] = []
	for i in boots.skin.get_bind_count():
		var bone := target.find_bone(boots.skin.get_bind_name(i))
		if bone < 0:
			bone = boots.skin.get_bind_bone(i)
		transforms.append(target.global_transform * target.get_bone_global_pose(bone) * boots.skin.get_bind_pose(i))
	var lowest := INF
	for surface in boots.mesh.get_surface_count():
		var arrays := boots.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var binds: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		for i in vertices.size():
			var point := Vector3.ZERO
			for j in range(4*i,4*i+4):
				point += (transforms[binds[j]] * vertices[i]) * weights[j]
			lowest = minf(lowest,point.y)
	return lowest - host.player.global_position.y

func check_pose(label: String) -> void:
	var worst := 0.0
	for i in target.get_bone_count():
		var j := driver.find_bone(target.get_bone_name(i))
		var source := driver.get_bone_global_pose(j).basis * driver.get_bone_global_rest(j).basis.inverse()
		var result := target.get_bone_global_pose(i).basis * target.get_bone_global_rest(i).basis.inverse()
		worst = maxf(worst,source.get_rotation_quaternion().angle_to(result.get_rotation_quaternion()))
	var hip := target.find_bone("Hips")
	var source_hip := driver.find_bone("Hips")
	var delta := target.get_bone_global_pose(hip).origin-driver.get_bone_global_pose(source_hip).origin
	check(worst < .003 and delta.length()<.001 and target.global_transform.is_equal_approx(driver.global_transform),label+" pose error "+str(worst))

func run() -> void:
	host = load("res://game/World.tscn").instantiate()
	root.add_child(host)
	await frames(120)
	var rig = host.player.rig
	driver = rig.skeleton
	display = rig.body.get_node_or_null("DenimDisplay")
	if not display:
		quit(1)
		return
	target = display.skeleton
	# RC11 binds inert equipment to the visible hand, so descendants include
	# deliberately hidden, unskinned cosmetic objects. Keep the original
	# nine bound skin/visibility checks and independently check the bounded
	# neutral cosmetic pool instead of treating these as extra characters.
	var meshes:Array[MeshInstance3D]=[]
	var decorative:Array[MeshInstance3D]=[]
	for n:MeshInstance3D in display.find_children("*","MeshInstance3D",true,false):
		if n.skin!=null:meshes.append(n)
		else:decorative.append(n)
	check(meshes.size()==9 and target.get_bone_count()==55 and not rig.character_mesh.visible,"single dressed player")
	var role_counts:Dictionary={"FieldPropMesh":0,"AccentStar":0,"DecorativeStripe":0}
	var neutral_hidden:=true
	for n in decorative:
		role_counts[String(n.name)]=int(role_counts.get(String(n.name),0))+1
		neutral_hidden=neutral_hidden and not n.is_visible_in_tree() and n.skin==null
	check(decorative.size()==7 and role_counts=={"FieldPropMesh":3,"AccentStar":2,"DecorativeStripe":2},"exact three inert props and four cosmetic pool meshes")
	check(neutral_hidden,"all seven decorative meshes hidden in neutral; no duplicate bound skin")
	for mesh in meshes:
		check(mesh.is_visible_in_tree() and mesh.get_node(mesh.skeleton)==target,mesh.name)
		if mesh.name == "Boots":
			var height := sole_height(mesh)
			check(absf(height)<.02,"standing sole relative to player origin (m): "+str(height))
	check_pose("idle")
	var hand := target.find_bone("LeftHand")
	var start := target.get_bone_global_pose(hand).origin
	host.controls.vehicle_edge = true
	var visited := {}
	var moved := 0.0
	for i in 550:
		await process_frame
		var state: String = host.session.state
		moved = maxf(moved,start.distance_to(target.get_bone_global_pose(hand).origin))
		if not visited.has(state):
			visited[state] = true
			check_pose(state)
		if state=="drive": break
	var approach_label := "actual approach and fade transfer" if host.session.car.uses_static_transfer() else "animated approach and boarding"
	check(visited.has("approach") and visited.has("enter") and visited.has("drive") and moved>.1,approach_label)
	if host.session.state=="drive":
		await frames(12)
		check_pose("seated")
		host.set_view(host.rig.CABIN)
		check(not display.is_visible_in_tree(),"hidden in cabin")
		host.set_view(0)
		if host.session.car.uses_static_transfer():
			check(not display.is_visible_in_tree() and not rig.character_mesh.visible,"static transfer stays hidden in external view")
		else:
			check(display.is_visible_in_tree() and not rig.character_mesh.visible,"animated external view restored")
		host.session.try_exit()
		for i in 330:
			await process_frame
			if host.session.state=="foot": break
		await frames(15)
		check(host.session.state=="foot" and display.is_visible_in_tree(),"exit to foot")
		check_pose("after exit")
	print("DENIM WORLD ", "FAIL" if failed else "PASS")
	host.queue_free()
	await process_frame
	quit(1 if failed else 0)
