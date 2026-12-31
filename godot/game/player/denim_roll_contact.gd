extends RefCounted
## Compact visible-skin tuck and shoulder passage. Only local joint rotations and
## pelvis presentation are adjusted; travel/duration/collider remain physics-owned.
const PROBES=preload("res://game/player/denim_roll_probes.gd")
var sk:Skeleton3D
var actor:CharacterBody3D
var rig:Node3D
var joints:=PackedInt32Array()
var slot:=PackedInt32Array()
var offsets:=PackedVector3Array()
var weights:=PackedFloat32Array()
var starts:=PackedInt32Array()
var poses:Array[Transform3D]=[]
var query:=PhysicsRayQueryParameters3D.new()
var usable:=false
var dy:=0.
func configure(skeleton:Skeleton3D,player:CharacterBody3D,driver:Node3D)->void:
	sk=skeleton;actor=player;rig=driver
	for n in PROBES.NAMES:
		var b:=sk.find_bone(n)
		if b<0:return
		joints.append(b)
	for p in PROBES.DATA:
		starts.append(slot.size())
		for k in range(0,p.size(),5):
			slot.append(int(p[k]));offsets.append(Vector3(float(p[k+1]),float(p[k+2]),float(p[k+3])));weights.append(float(p[k+4]))
	starts.append(slot.size());poses.resize(joints.size())
	query.collision_mask=1;query.exclude=[actor.get_rid()];usable=true
func reset()->void:dy=0.
func _rot(i:int)->Quaternion:return sk.get_bone_global_pose(joints[i]).basis.orthonormalized().get_rotation_quaternion()
func _at(i:int)->Vector3:return sk.to_global(sk.get_bone_global_pose(joints[i]).origin)
func _turn(i:int,axis:Vector3,degrees:float)->void:
	if absf(degrees)<.00001:return
	var local_axis:=(sk.global_transform.basis.inverse()*axis).normalized()
	var parent:=sk.get_bone_parent(joints[i])
	var before:=_rot(i)
	var pq:=sk.get_bone_global_pose(parent).basis.orthonormalized().get_rotation_quaternion()
	sk.set_bone_pose_rotation(joints[i],(pq.inverse()*Quaternion(local_axis,deg_to_rad(degrees))*before).normalized())
func _steer(i:int,j:int,goal:Vector3,w:float,cap:float)->void:
	if w<=.00001:return
	var old:=(_at(j)-_at(i)).normalized();var want:=goal.normalized()
	var axis:=old.cross(want);var theta:=rad_to_deg(old.angle_to(want))
	if axis.length_squared()>.00000001:_turn(i,axis.normalized(),minf(theta,cap)*w)
func _floor(p:Vector3)->Dictionary:
	query.from=Vector3(p.x,actor.global_position.y+.16,p.z)
	query.to=query.from-Vector3.UP*.43
	var hit:=actor.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or Vector3(hit.normal).y<.83:return {}
	return hit
func _floor_gap(n:Vector3)->float:
	for i in joints.size():poses[i]=sk.get_bone_global_pose(joints[i])
	var local_n:=sk.global_transform.basis.transposed()*n
	var low:=INF;var sample:=Vector3.ZERO
	for i in starts.size()-1:
		var p:=Vector3.ZERO
		for k in range(starts[i],starts[i+1]):
			var pose:=poses[slot[k]]
			p+=pose.basis*offsets[k]+pose.origin*weights[k]
		var y:=p.dot(local_n)
		if y<low:low=y;sample=sk.to_global(p)
	# Never extend an assumed floor through a gap, step, or side wall.
	var hit:=_floor(sample)
	if hit.is_empty():return INF
	return (sample-Vector3(hit.position)).dot(Vector3(hit.normal))/Vector3(hit.normal).y
func apply(delta:float)->void:
	if not usable or not actor.is_on_floor():reset();return
	var n:=actor.get_floor_normal()
	if n.y<.83:reset();return
	var t:=clampf(float(rig._jump_selector._land_elapsed)/maxf(.001,float(rig._jump_selector._land_duration)),0.,1.)*1.08
	if t<=.06 or t>=.79:reset();return
	var f:Vector3=actor.get("_impact_heading")
	if f.length_squared()<.9:f=-actor.global_transform.basis.z
	f=f.slide(n).normalized()
	var back:=-f;var side:=f.cross(n).normalized()
	var wa:=smoothstep(.18,.31,t)*(1.-smoothstep(.435,.57,t))
	var wc:=smoothstep(.249,.333,t)*(1.-smoothstep(.449,.575,t))
	var late:=smoothstep(.375,.425,t)*(1.-smoothstep(.482,.575,t))
	_turn(1,back,3.6*wa);_turn(10,back,1.7*wa);_turn(11,back,11.*wa)
	_turn(12,back,37.4*wc);_turn(13,back,-55.7*wc);_turn(14,back,-20.8*wc-27.*late)
	_turn(32,back,42.5*.55*wa);_turn(33,back,42.5*.45*wa)
	_turn(32,side,-38.9*.55*wa);_turn(33,side,-38.9*.45*wa)
	var early:=smoothstep(.218,.278,t)*(1.-smoothstep(.325,.39,t))
	_turn(13,back,-20.*early);_turn(14,side,42.*early)
	var u:=(_at(11)-_at(1)).normalized();var l:=(_at(2)-_at(6)).normalized()
	var front:=l.cross(u).normalized()
	var legs:=.92*smoothstep(.219,.323,t)*(1.-smoothstep(.46,.64,t))
	var arms:=.45*smoothstep(.245,.36,t)*(1.-smoothstep(.46,.60,t))
	for q in [0,1]:
		var sign_side:=1. if q==0 else -1.
		var a:=2 if q==0 else 6
		_steer(a,a+1,front*.87+u*.44+l*sign_side*.17,legs,92.)
		_steer(a+1,a+2,-front*.28-u*.93+l*sign_side*.12,legs,116.)
		a=13 if q==0 else 36
		_steer(a,a+1,front*.30-u*.60+l*sign_side*(.45 if q==0 else .62),arms*(1. if q==0 else .68),70.)
		_steer(a+1,a+2,front*.28+u*.80+l*sign_side*(.16 if q==0 else .33),arms*(1. if q==0 else .68),92.)
	# A bounded continuous pelvis correction uses actual weighted skin extrema.
	# Vertical offset is never written to the actor or collision capsule.
	var gap:=_floor_gap(n)
	if is_inf(gap):dy=move_toward(dy,0.,delta*1.8)
	else:
		var envelope:=smoothstep(.065,.14,t)*(1.-smoothstep(.59,.76,t))
		var goal:=clampf(.004-gap,-.13,.14)*envelope
		dy=move_toward(dy,goal,delta*1.8)
		if gap+dy<-.004 and t<.69:dy=minf(.14,maxf(dy,-.004-gap))
	var hips:=joints[1];var parent:=sk.get_bone_parent(hips)
	var basis:=sk.global_transform.basis*sk.get_bone_global_pose(parent).basis
	sk.set_bone_pose_position(hips,sk.get_bone_pose_position(hips)+basis.inverse()*(Vector3.UP*dy))
