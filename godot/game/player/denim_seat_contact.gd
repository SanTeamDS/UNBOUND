extends RefCounted
## Post-retarget visible Denim sole correction. Exterior only. No car edits.
const SUPPORT=preload("res://game/interaction/seat_ground_contact.gd")
var sk:Skeleton3D
var p:CharacterBody3D
var session:Node
var car:Node3D
var exit_floor_world:=Vector3.INF
var solver:=SUPPORT.new()
var ids:Dictionary={}
var initialized:=false
var active:=false

func configure(display:Node3D,_rig:Node3D,player:CharacterBody3D,s:Node)->void:
	sk=display.skeleton
	p=player
	session=s
	initialized=false
	reset()
	var boots:=display.find_child("Boots",true,false) as MeshInstance3D
	if sk==null or boots==null or boots.skin==null or boots.mesh==null:return
	for side in ["Left","Right"]:
		for tag in ["UpperLeg","LowerLeg","Foot","Toes"]:
			var n:String=side+tag
			ids[n]=sk.find_bone(n)
			if ids[n]<0:return
	solver.setup_mesh(sk,boots)
	initialized=not solver.points[0].is_empty() and not solver.points[1].is_empty()

func reset()->void:
	active=false
	exit_floor_world=Vector3.INF

func apply(_dt:float)->void:
	if not initialized or not is_instance_valid(session):return
	if session.has_method("uses_static_transfer") and session.uses_static_transfer():
		reset()
		return
	if session.state not in ["enter","exit"] or session.phase>=.74:
		reset()
		return
	car=session.car
	if not is_instance_valid(car) or not car.has_seat():return
	if not active:
		solver.begin(p)
		active=true
	if session.state=="exit":exit_floor_world=session.pose.exit_floor_world
	var phase:=float(session.phase)
	solver.correct(self,maxf(.023,phase) if session.state=="enter" else phase,session.state=="exit")

func world(n:String)->Vector3:
	return sk.to_global(sk.get_bone_global_pose(ids[n]).origin)

func _rotation(i:int)->Quaternion:
	return sk.get_bone_global_pose(i).basis.orthonormalized().get_rotation_quaternion()

func _rotate(i:int,q:Quaternion)->void:
	var parent:=sk.get_bone_parent(i)
	sk.set_bone_pose_rotation(i,(_rotation(parent).inverse()*q).normalized() if parent>=0 else q.normalized())

func _aim(i:int,a:Vector3,b:Vector3)->void:
	if minf(a.length_squared(),b.length_squared())>.0000001:
		_rotate(i,Quaternion(a.normalized(),b.normalized())*_rotation(i))

func chain(side:String,_leg:bool,target:Vector3,pole:Vector3,_weight:float)->void:
	var a:int=ids[side+"UpperLeg"];var b:int=ids[side+"LowerLeg"];var c:int=ids[side+"Foot"]
	var pa:=sk.get_bone_global_pose(a).origin
	var pb:=sk.get_bone_global_pose(b).origin
	var pc:=sk.get_bone_global_pose(c).origin
	var axis:Vector3=sk.to_local(target)-pa
	var length:=axis.length()
	if length<.0001:return
	axis/=length
	var l1:=pa.distance_to(pb);var l2:=pb.distance_to(pc)
	length=clampf(length,absf(l1-l2)+.0001,l1+l2-.0001)
	var end_rot:=_rotation(c)
	var bend:Vector3=(sk.global_basis.inverse()*pole).slide(axis)
	if bend.length_squared()<.000001:bend=(Vector3.FORWARD if absf(axis.z)<.8 else Vector3.UP).slide(axis)
	var u:float=(l1*l1-l2*l2+length*length)/(2.*length)
	var aim:=axis*u+bend.normalized()*sqrt(maxf(0.,l1*l1-u*u))
	_aim(a,pb-pa,aim)
	pb=sk.get_bone_global_pose(b).origin;pc=sk.get_bone_global_pose(c).origin
	_aim(b,pc-pb,pa+axis*length-pb)
	_rotate(c,end_rot)
