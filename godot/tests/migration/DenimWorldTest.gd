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
	var heel := Vector2.ZERO
	var toe := Vector2.ZERO
	var width := Vector2.ZERO
	var ankle: Array[Vector3] = []
	for side in ["Left","Right"]:
		ankle.append(target.get_bone_global_rest(target.find_bone(side+"Foot")).origin)
	for surface in boots.mesh.get_surface_count():
		var arrays := boots.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var binds: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		for i in vertices.size():
			var side := 0 if vertices[i].x > 0 else 1
			var z := vertices[i].z-ankle[side].z
			width[side] = maxf(width[side],2.*absf(absf(vertices[i].x)-.118))
			heel[side] = maxf(heel[side],-z)
			toe[side] = maxf(toe[side],z)
			var point := Vector3.ZERO
			for j in range(4*i,4*i+4):
				point += (transforms[binds[j]] * vertices[i]) * weights[j]
			lowest = minf(lowest,point.y)
	for i in 2:
		check(width[i]>.105 and width[i]<.123,"boot %d width %.3f m" % [i,width[i]])
		check(absf(heel[i]-.060)<.002 and absf(toe[i]-.214)<.002,"boot %d heel %.3f toe %.3f m" % [i,heel[i],toe[i]])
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

# Measure the visible skin's joints in car space per unit of transition
# phase. Normalise to a 60 Hz step so rendering FPS does not set the limit.
const TRACKED := ["Hips","Head","LeftLowerLeg","RightLowerLeg","LeftLowerArm","RightLowerArm","LeftFoot","RightFoot","LeftHand","RightHand"]
var previous := PackedVector3Array()
var peak := PackedFloat32Array()
var last_phase := -1.

func track_boarding() -> void:
	var phase: float = host.session.phase
	var frame: Transform3D = host.session.car.global_transform.affine_inverse()*target.global_transform
	if previous.is_empty():
		previous.resize(TRACKED.size())
		peak.resize(TRACKED.size())
		peak.fill(0.)
	var ticks := absf(phase-last_phase)*(168. if host.session.state=="enter" else 156.)
	for i in TRACKED.size():
		var pos := frame*target.get_bone_global_pose(target.find_bone(TRACKED[i])).origin
		if last_phase>=0. and ticks>.01:
			peak[i]=maxf(peak[i],pos.distance_to(previous[i])/ticks)
		previous[i]=pos
	last_phase=phase

func check_boarding(label: String) -> void:
	print(label," peak joint travel (m/60 Hz): ",peak)
	check(peak.size()==TRACKED.size() and peak[0]<.05 and peak[2]<.085 and peak[3]<.085 and Array(peak).max()<.115,label+" continuous hips, knees, elbows, wrists and boots")
	last_phase=-1.
	previous.clear()
	peak.clear()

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
		if state=="enter":track_boarding()
		moved = maxf(moved,start.distance_to(target.get_bone_global_pose(hand).origin))
		if not visited.has(state):
			visited[state] = true
			check_pose(state)
		if state=="drive": break
	check_boarding("enter")
	check(visited.has("approach") and visited.has("enter") and visited.has("drive") and moved>.1,"animated approach and boarding")
	if host.session.state=="drive":
		await frames(12)
		check_pose("seated")
		host.set_view(host.rig.CABIN)
		check(not display.is_visible_in_tree(),"hidden in cabin")
		host.set_view(0)
		check(display.is_visible_in_tree() and not rig.character_mesh.visible,"external view restored")
		host.session.try_exit()
		for i in 330:
			await process_frame
			if host.session.state=="exit":track_boarding()
			if host.session.state=="foot": break
		check_boarding("exit")
		await frames(15)
		check(host.session.state=="foot" and display.is_visible_in_tree(),"exit to foot")
		check_pose("after exit")
	print("DENIM WORLD ", "FAIL" if failed else "PASS")
	host.vehicle_audio.bind_vehicle(null)
	host.queue_free()
	# Allow the audio mixer to release queued playback before closing Godot.
	var until := Time.get_ticks_msec() + 350
	while Time.get_ticks_msec() < until:
		OS.delay_msec(8)
		await process_frame
	quit(1 if failed else 0)
