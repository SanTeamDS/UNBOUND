extends RefCounted
## Display-only upper-body recoil from a real finite moving door leaf.
## The source pose, pelvis, legs, physical body/collider, and camera are untouched.
## No persistent pose state, no fake wall, no collision-driven locomotion change.
const PROBES = preload("denim_door_probes.gd")
const CLEAR := .010
const EDGE := .025
const MAX_TURN := deg_to_rad(50.0)
var sk: Skeleton3D
var actor: CharacterBody3D
var rig: Node3D
var session: Node
var joints := PackedInt32Array()
var start := PackedInt32Array()
var slot := PackedInt32Array()
var offsets := PackedVector3Array()
var weights := PackedFloat32Array()
var poses: Array[Transform3D] = []
var spine := -1
var usable := false
# Diagnostic only; recomputed from scratch each call.
var applied_degrees := 0.0

func configure(skeleton: Skeleton3D, player: CharacterBody3D, driver: Node3D, vehicle_session: Node = null) -> void:
	sk=skeleton;actor=player;rig=driver;session=vehicle_session
	for n in PROBES.NAMES:
		var j:=sk.find_bone(n)
		if j<0:return
		joints.append(j)
	for p in PROBES.DATA:
		start.append(slot.size())
		for k in range(0,p.size(),5):
			slot.append(int(p[k]))
			offsets.append(Vector3(float(p[k+1]),float(p[k+2]),float(p[k+3])))
			weights.append(float(p[k+4]))
	start.append(slot.size())
	poses.resize(joints.size())
	spine=sk.find_bone("Spine")
	usable=spine>=0

func _turn(axis_world: Vector3, angle: float, display_basis: Basis) -> void:
	var axis: Vector3=(display_basis.inverse()*axis_world).normalized()
	var p:=sk.get_bone_parent(spine)
	var old:=sk.get_bone_global_pose(spine).basis.orthonormalized().get_rotation_quaternion()
	var parent_q:=sk.get_bone_global_pose(p).basis.orthonormalized().get_rotation_quaternion()
	sk.set_bone_pose_rotation(spine,(parent_q.inverse()*Quaternion(axis,angle)*old).normalized())

func _required(box: Transform3D, ext: Vector3, axis_index: int, side: float, draw: Transform3D) -> float:
	var local_to_box:=box.affine_inverse()*draw
	var pivot:=local_to_box*sk.get_bone_global_pose(spine).origin
	var pivot_gap:=side*pivot[axis_index]-ext[axis_index]
	var other:=2 if axis_index==0 else 0
	var max_angle:=0.0
	for k in joints.size():
		poses[k]=sk.get_bone_global_pose(joints[k])
	for i in start.size()-1:
		var p:=Vector3.ZERO
		for k in range(start[i],start[i+1]):
			p+=(poses[slot[k]]*offsets[k])*weights[k]
		p=local_to_box*p
		var edge_margin:=minf(ext[other]+EDGE-absf(p[other]),ext.y+EDGE-absf(p.y))
		if edge_margin<=0.0:continue
		var gap:=side*p[axis_index]-ext[axis_index]
		if gap>=CLEAR:continue
		# Analytic rigid rotation about the spine: the horizontal projection is
		# a*cos(theta)+b*sin(theta). All selected points are genuine skin
		# weighted to the core; recompute after a bounded correction.
		var a:=side*(p[axis_index]-pivot[axis_index])
		var b:=p.y-pivot.y
		if b<=.035:continue
		var r:=sqrt(a*a+b*b)
		if r<=.00001:continue
		var theta:=asin(clampf((CLEAR-pivot_gap)/r,-1.,1.))-atan2(a,b)
		max_angle=maxf(max_angle,theta*smoothstep(0.,EDGE,edge_margin))
	return clampf(max_angle,0.,MAX_TURN)

func apply() -> void:
	applied_degrees=0.
	if not usable or not is_instance_valid(actor) or not is_instance_valid(sk) or not actor.is_inside_tree():return
	# Source action/seat/grip owns all connected hands and contacts. This is
	# only a regular foot or airborne door encounter; all city/track/no-door
	# frames take the immediate no-op branch.
	if is_instance_valid(session) and session.state!="foot":return
	if rig._park_active or actor._air_hanging or rig._state_key.begins_with("gear/"):return
	if rig._leaving_parkour and rig._blend_elapsed<rig._blend_duration:return
	if rig._landing_visual and actor._landing_variant=="brace":return
	var tree:=actor.get_tree()
	if not tree.has_group("push_door_leaf"):return
	var draw:=sk.get_global_transform_interpolated()
	var center:=actor.get_global_transform_interpolated().origin+Vector3.UP*.90
	for n in tree.get_nodes_in_group("push_door_leaf"):
		if not n is AnimatableBody3D or n.is_queued_for_deletion() or not n.is_inside_tree():continue
		var c:=n.get_node_or_null("LeafCollision") as CollisionShape3D
		if c==null or c.disabled or not c.shape is BoxShape3D:continue
		var box:Transform3D=n.get_global_transform_interpolated()*c.transform
		var ext:Vector3=c.shape.size*.5
		var local:=box.affine_inverse()*center
		if absf(local.x)>ext.x+.70 or absf(local.z)>ext.z+.88 or absf(local.y)>ext.y+.85:continue
		# When the actor is truly alongside the latch, use its finite end face
		# rather than extending an imaginary infinite door plane.
		var axis_index:=0 if absf(local.x)>ext.x+.14 and absf(local.z)<ext.z+.17 else 2
		var side:=1.0 if local[axis_index]>=0.0 else -1.0
		var away:Vector3=box.basis[axis_index]*side
		away.y=0.;away=away.normalized()
		if away.length_squared()<.9:continue
		var angle:=minf(_required(box,ext,axis_index,side,draw),maxf(0.,MAX_TURN-deg_to_rad(applied_degrees)))
		if angle<=.001:continue
		# No history, no render-root shift and no skeletal scale/translation.
		_turn(Vector3.UP.cross(away).normalized(),angle,draw.basis)
		applied_degrees+=rad_to_deg(angle)
