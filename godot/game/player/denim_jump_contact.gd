extends RefCounted
## Pure display-only correction for Denim's right-hand braced landing.
## The source pose placed boots above the surface and pushed fingers through it.
## Never changes flight, the driver, the physics root, accepted reach or an input.
const PROBES=preload("res://game/player/denim_brace_probes.gd")
var sk:Skeleton3D
var actor:CharacterBody3D
var rig:Node3D
var ids:=PackedInt32Array()
var slot:=PackedInt32Array()
var pos:=PackedVector3Array()
var weights:=PackedFloat32Array()
var starts:=PackedInt32Array()
var zone:=PackedInt32Array()
var pose:Array[Transform3D]=[]
var minima:=PackedFloat32Array([INF,INF,INF])
var support:=PackedVector3Array([Vector3.ZERO,Vector3.ZERO,Vector3.ZERO])
var query:=PhysicsRayQueryParameters3D.new()
var hips:=-1
var arm:=-1
var elbow:=-1
var hand:=-1
var index_root:=-1
var little_root:=-1
var digits:=PackedInt32Array()
var tip_child:=PackedInt32Array()
var prior_q:=Quaternion.IDENTITY
var has_q:=false
var palm_blocked:=false
var hand_room_box:=BoxShape3D.new()
var hand_room_query:=PhysicsShapeQueryParameters3D.new()
var reach:=0.0
var pelvis_dy:=0.
var usable:=false
var roll:=preload("res://game/player/denim_roll_contact.gd").new()
var legs:=PackedInt32Array()
var foot_anchors:=PackedVector3Array([Vector3.ZERO,Vector3.ZERO])
var foot_owners:Array=[null,null]
var palm_anchor:=Vector3.ZERO
var palm_owner:Object
var palm_anchored:=false
var spine:=-1
var chest:=-1
var neck:=-1
var arms:=PackedInt32Array()
var wall_query:=PhysicsRayQueryParameters3D.new()
func configure(display:Node3D,driver:Node3D,player:CharacterBody3D,_session=null)->void:
	rig=driver;actor=player;sk=display.skeleton
	hips=sk.find_bone("Hips");arm=sk.find_bone("RightUpperArm");elbow=sk.find_bone("RightLowerArm");hand=sk.find_bone("RightHand")
	if mini(mini(hips,arm),mini(elbow,hand))<0:return
	index_root=sk.find_bone("RightIndexProximal");little_root=sk.find_bone("RightLittleProximal")
	for finger in ["Index","Middle","Ring","Little","Thumb"]:
		var stages=["Proximal","Intermediate","Distal"] if finger!="Thumb" else ["Metacarpal","Proximal","Distal"]
		for i in stages.size():
			var digit:=sk.find_bone("Right"+finger+String(stages[i]))
			if digit<0:return
			digits.append(digit)
			tip_child.append(sk.find_bone("Right"+finger+String(stages[i+1])) if i<2 else -1)
	var lookup:Dictionary={}
	for p in PROBES.DATA:
		starts.append(slot.size());zone.append(int(p[0]))
		for k in range(1,p.size(),5):
			var id:=sk.find_bone(PROBES.NAMES[int(p[k])])
			if id<0:return
			if not lookup.has(id):lookup[id]=ids.size();ids.append(id)
			slot.append(lookup[id]);pos.append(Vector3(float(p[k+1]),float(p[k+2]),float(p[k+3])));weights.append(float(p[k+4]))
	starts.append(slot.size());pose.resize(ids.size());query.collision_mask=1;query.exclude=[actor.get_rid()];usable=true
	# A braced hand can reach from the torso to its fingertips. Reserve only the
	# front/right quarter swept by this clip. Query the actual nearby colliders
	# above the support facet (including another face of the same concave body).
	var rest:=func(b:int)->Vector3:return sk.global_transform*sk.get_bone_global_rest(b).origin
	reach=rest.call(arm).distance_to(rest.call(elbow))+rest.call(elbow).distance_to(rest.call(hand))+rest.call(hand).distance_to(rest.call(digits[5]))+.025
	hand_room_box.size=Vector3(reach*.86,.235,reach*1.07)
	hand_room_query.shape=hand_room_box;hand_room_query.collision_mask=actor.collision_mask
	hand_room_query.exclude=[actor.get_rid()];hand_room_query.margin=.001
	for n in ["LeftUpperLeg","LeftLowerLeg","LeftFoot","RightUpperLeg","RightLowerLeg","RightFoot"]:legs.append(sk.find_bone(n))
	spine=sk.find_bone("Spine");chest=sk.find_bone("Chest");neck=sk.find_bone("Neck")
	for n in ["LeftUpperArm","LeftLowerArm","LeftHand","RightUpperArm","RightLowerArm","RightHand"]:arms.append(sk.find_bone(n))
	wall_query.collision_mask=actor.collision_mask;wall_query.exclude=[actor.get_rid()]
	roll.configure(sk,actor,rig)
func reset()->void:
	pelvis_dy=0.;has_q=false;palm_blocked=false;palm_anchored=false;palm_owner=null
	foot_owners=[null,null];roll.reset()
func _blocked_hand_room(at:Vector3,n:Vector3)->bool:
	var forward:=(-actor.global_transform.basis.z).slide(n).normalized()
	if forward.length_squared()<.9:return true
	var right:=forward.cross(n).normalized()
	var anchor:Vector3=actor.global_position-n*(actor.global_position-at).dot(n)
	var center:=anchor+right*reach*.38+forward*reach*.54+n*(.016+hand_room_box.size.y*.5)
	hand_room_query.transform=Transform3D(Basis(right,n,-forward),center)
	return not actor.get_world_3d().direct_space_state.intersect_shape(hand_room_query,1).is_empty()
func _floor_point(p:Vector3,actual_normal:=Vector3.ZERO)->Dictionary:
	# Inspect the actual supporting facet directly beneath the witness, rather
	# than extending a hypothetical horizontal plane past a step or ledge.
	var normal:=actual_normal if actual_normal.length_squared()>.9 else actor.get_floor_normal()
	var steep:=normal.y<.995
	var from:=Vector3(p.x,actor.global_position.y+(.46 if steep else .18),p.z)
	query.from=from;query.to=from-Vector3.UP*(.88 if steep else .43)
	var hit:=actor.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or Vector3(hit.normal).y<.72:return {}
	if steep and (Vector3(hit.normal).dot(normal)<.94 or absf((Vector3(hit.position)-actor.global_position).dot(normal))>.092):return {}
	return hit
func _probe(n:Vector3)->void:
	for j in ids.size():pose[j]=sk.get_bone_global_pose(ids[j])
	var local_n:=sk.global_transform.basis.transposed()*n
	minima.fill(INF)
	for i in zone.size():
		var p:=Vector3.ZERO
		for k in range(starts[i],starts[i+1]):
			var t:=pose[slot[k]];p+=t.basis*pos[k]+t.origin*weights[k]
		var y:=local_n.dot(p);var g:=zone[i]
		if y<minima[g]:minima[g]=y;support[g]=sk.to_global(p)
func _global_rot(b:int)->Quaternion:return sk.get_bone_global_pose(b).basis.orthonormalized().get_rotation_quaternion()
func _set_rot(b:int,rotation:Quaternion)->void:
	var parent:=sk.get_bone_parent(b);sk.set_bone_pose_rotation(b,(_global_rot(parent).inverse()*rotation).normalized())
func _elbow_solve(dy:float)->void:
	_solve_chain(arm,elbow,hand,Vector3.UP*dy)
func _solve_chain(upper:int,lower:int,end:int,world_delta:Vector3,pole_bias:=Vector3.ZERO)->void:
	if mini(upper,mini(lower,end))<0 or (world_delta.length_squared()<.0000000001 and pole_bias.length_squared()<.0000000001):return
	var a:=sk.get_bone_global_pose(upper).origin;var b:=sk.get_bone_global_pose(lower).origin;var c:=sk.get_bone_global_pose(end).origin
	var goal:=c+sk.global_transform.basis.inverse()*world_delta
	var axis:=(goal-a).normalized();var l1:=a.distance_to(b);var l2:=b.distance_to(c)
	var d:=clampf(a.distance_to(goal),absf(l1-l2)+.001,l1+l2-.001)
	var pole:=(b-a)-axis*(b-a).dot(axis)
	var bias:=sk.global_transform.basis.inverse()*pole_bias
	pole+=bias-axis*bias.dot(axis)
	if pole.length_squared()<.0000001:return
	var s:=(l1*l1-l2*l2+d*d)/(2.*d)
	var new_b:=a+axis*s+pole.normalized()*sqrt(maxf(0.,l1*l1-s*s))
	var end_rot:=_global_rot(end)
	_set_rot(upper,Quaternion((b-a).normalized(),(new_b-a).normalized())*_global_rot(upper))
	var c2:=sk.get_bone_global_pose(end).origin;var b2:=sk.get_bone_global_pose(lower).origin
	_set_rot(lower,Quaternion((c2-b2).normalized(),(a+axis*d-b2).normalized())*_global_rot(lower))
	_set_rot(end,end_rot)
# Open only the support hand while it approaches a measured walkable surface.
# Across-hand landmarks define the *palm* side; no rig-axis assumption for wrist.
func _open_palm(normal:Vector3,w:float,finger_w:float)->void:
	if maxf(w,finger_w)<=0. or index_root<0 or little_root<0:return
	var nw:Vector3=(sk.global_transform.basis.inverse()*normal).normalized()
	var wrist:=sk.get_bone_global_pose(hand).origin
	var i:=sk.get_bone_global_pose(index_root).origin-wrist
	var l:=sk.get_bone_global_pose(little_root).origin-wrist
	var palm:=i.cross(l).normalized()
	if palm.length_squared()<.95:return
	var angle:=palm.angle_to(-nw)
	if angle>.00001:
		var q:=Quaternion(palm,-nw)
		_set_rot(hand,Quaternion.IDENTITY.slerp(q,minf(w,deg_to_rad(58.)/angle))*_global_rot(hand))
	for j in digits.size():
		var b:=digits[j]
		var neutral:=sk.get_bone_rest(b).basis.orthonormalized().get_rotation_quaternion()
		sk.set_bone_pose_rotation(b,sk.get_bone_pose_rotation(b).slerp(neutral,finger_w))
		var child:=tip_child[j]
		if child<0:continue
		var d:Vector3=(sk.get_bone_global_pose(child).origin-sk.get_bone_global_pose(b).origin).normalized()
		var tangent:=d.slide(nw)
		if tangent.length_squared()<.1:continue
		var thumb:=j>=12
		var flat:=(tangent.normalized()+nw*(.10 if thumb else -.31)).normalized()
		var phi:=d.angle_to(flat)
		if phi>.0001:_set_rot(b,Quaternion.IDENTITY.slerp(Quaternion(d,flat),minf(w,deg_to_rad(37. if thumb else 26.)/phi))*_global_rot(b))

func _at(b:int)->Vector3:return sk.to_global(sk.get_bone_global_pose(b).origin)
func _shift_hips(d:float)->void:
	var parent:=sk.get_bone_parent(hips)
	var basis:=sk.global_transform.basis*sk.get_bone_global_pose(parent).basis
	sk.set_bone_pose_position(hips,sk.get_bone_pose_position(hips)+basis.inverse()*(Vector3.UP*d))
func _turn(b:int,axis:Vector3,degrees:float)->void:
	if b<0 or absf(degrees)<.00001:return
	_set_rot(b,Quaternion((sk.global_transform.basis.inverse()*axis).normalized(),deg_to_rad(degrees))*_global_rot(b))
func _moving_arm_clearance()->void:
	if arms.size()!=6 or chest<0:return
	var center:=_at(chest)
	for i in 2:
		var q:=i*3;var at:=_at(arms[q+2])
		var from:=Vector3(center.x,at.y,center.z)
		var d:=at-from
		if d.length_squared()<.04:continue
		wall_query.from=from;wall_query.to=at+d.normalized()*.24
		var hit:=actor.get_world_3d().direct_space_state.intersect_ray(wall_query)
		if hit.is_empty():
			var lower_y:=minf(at.y,_at(arms[q+1]).y)-.035
			wall_query.from=Vector3(from.x,lower_y,from.z)
			wall_query.to=Vector3(at.x,lower_y,at.z)+Vector3(d.x,0.,d.z).normalized()*.24
			hit=actor.get_world_3d().direct_space_state.intersect_ray(wall_query)
		if hit.is_empty() or absf(Vector3(hit.normal).y)>.38:continue
		var n:Vector3=hit.normal;var gap:=n.dot(at-Vector3(hit.position))
		if gap<.22:
			_solve_chain(arms[q],arms[q+1],arms[q+2],n*clampf(.22-gap,0.,.39))
func _settle_arms(p:float,n:Vector3)->void:
	var w:=smoothstep(.06,.18,p)*(1.-smoothstep(.68,.90,p))
	if w<=.001:return
	var f:=(-actor.global_transform.basis.z).slide(n).normalized()
	var side:=f.cross(n).normalized()
	for i in 2:
		var q:=i*3;var sign_side:=-1. if i==0 else 1.
		var shoulder:=_at(arms[q]);var wrist:=_at(arms[q+2])
		var target:=shoulder+f*.32-n*.11+side*sign_side*.20
		_solve_chain(arms[q],arms[q+1],arms[q+2],(target-wrist).limit_length(.43)*w,side*sign_side*.06*w)
func _brace_elbows(t:float,n:Vector3)->void:
	var w:=smoothstep(.07,.15,t)*(1.-smoothstep(.34,.48,t))
	if w<=.0001:return
	var f:=(-actor.global_transform.basis.z).slide(n).normalized()
	var side:=f.cross(n).normalized()
	# Keep both wrist targets and hand rotations. Rotate only the elbow pole
	# away from the adjacent knee, rather than displacing an anchored palm.
	_solve_chain(arms[0],arms[1],arms[2],Vector3.ZERO,(n*.13-side*.06)*w)
	_solve_chain(arm,elbow,hand,Vector3.ZERO,(f*.13+side*.095)*w)
func _moving_pose(delta:float)->void:
	if legs.size()!=6:return
	var p:=clampf(float(rig._jump_selector._land_elapsed)/maxf(.001,float(rig._jump_selector._land_duration)),0.,1.)
	var w:=smoothstep(.03,.20,p)*(1.-smoothstep(.38,.85,p))
	var n:=actor.get_floor_normal()
	# Step assistance can report UP while the real supporting ramp facet is
	# oblique. Use the actual nearby support only for this special moving pose.
	var measured:=_floor_point(actor.global_position)
	var slope:=not measured.is_empty() and Vector3(measured.normal).y<.995 and absf(Vector3(measured.position).y-actor.global_position.y)<.085
	if slope:n=measured.normal
	if w<=.0001 and not slope:
		_moving_arm_clearance();return
	if n.y<.72:return
	_probe(n)
	var goals:=PackedVector3Array([_at(legs[2]),_at(legs[5])])
	var dy:=-w*(.075 if actor._landing_variant=="settle" else .065)
	_shift_hips(dy)
	# Keep the sampled stride ankle goals, never turn a swing foot into a plant.
	for i in 2:
		var q:=i*3
		_solve_chain(legs[q],legs[q+1],legs[q+2],goals[i]-_at(legs[q+2]))
	var forward:=-actor.global_transform.basis.z
	var side:=forward.cross(n).normalized()
	_turn(spine,side,-7.*w);_turn(chest,side,-5.*w);_turn(neck,side,5.*w)
	_probe(n)
	for i in 2:
		var hit:=_floor_point(support[i],n if slope else Vector3.ZERO)
		if hit.is_empty():continue
		var hn:Vector3=hit.normal;var gap:float=(support[i]-Vector3(hit.position)).dot(hn)/hn.y
		var q:=i*3
		# A brief loaded sole may meet the real ramp while the other remains
		# in swing. Settle has two planted legs; never force a high swing down.
		var max_down:=.055 if actor._landing_variant=="settle" else .040
		var max_gap:=.095 if actor._landing_variant=="settle" else .065
		if gap<max_gap:_solve_chain(legs[q],legs[q+1],legs[q+2],Vector3.UP*clampf(.003-gap,-max_down*w,.065))
	if actor._landing_variant=="settle":_settle_arms(p,n)
	_moving_arm_clearance()
func _brace_feet(t:float,n:Vector3)->void:
	if legs.size()!=6:return
	var lock:=smoothstep(.095,.15,t)*(1.-smoothstep(.36,.52,t))
	if lock<=.001:return
	_probe(n)
	for i in 2:
		var hit:=_floor_point(support[i])
		if hit.is_empty():foot_owners[i]=null;continue
		var hn:Vector3=hit.normal
		var gap:float=(support[i]-Vector3(hit.position)).dot(hn)/hn.y
		var q:=i*3;var at:=_at(legs[q+2])
		if foot_owners[i]==null and t<=.23 and gap<(.065 if n.y<.995 else .035):
			foot_anchors[i]=at;foot_owners[i]=hit.collider
		if not is_instance_valid(foot_owners[i]) or hit.collider!=foot_owners[i]:continue
		var correction:=(foot_anchors[i]-at).slide(hn).limit_length(.055)*lock
		correction+=Vector3.UP*clampf(.004-gap,-.060 if n.y<.995 else -.023,.045 if n.y<.995 else .033)*lock
		_solve_chain(legs[q],legs[q+1],legs[q+2],correction)
func apply(delta:float)->void:
	if usable and actor.is_on_floor() and rig._landing_visual:
		if actor._landing_variant=="roll" and "_impact_elapsed" in actor:
			roll.apply(delta);return
		if actor._landing_variant in ["moving","settle"]:
			_moving_pose(delta);return
	if not usable or not actor.is_on_floor() or not rig._landing_visual or actor._landing_variant!="brace" or rig._state_key!="jump/land_brace":
		reset();return
	var n:=actor.get_floor_normal()
	if n.y<.72:reset();return
	_probe(n)
	var lowest:=INF
	for k in 2:
		var hit:=_floor_point(support[k])
		if hit.is_empty():continue
		var hn:Vector3=hit.normal; var at:Vector3=hit.position
		lowest=minf(lowest,(support[k]-at).dot(hn)/hn.y)
	if is_inf(lowest):reset();return
	# Catch touchdown gradually, no teleport at the airborne-to-brace boundary.
	var t:=float(rig._jump_selector._land_elapsed)
	var fade:=smoothstep(0.,.09,t)*(1.-smoothstep(.72,.94,t/maxf(.001,rig._jump_selector._land_duration)))
	var want:=clampf(.004-lowest,-.095,.035)*fade
	pelvis_dy=move_toward(pelvis_dy,want,maxf(0.,delta)*1.15)
	var parent:=sk.get_bone_parent(hips)
	var parent_basis:=sk.global_transform.basis*sk.get_bone_global_pose(parent).basis
	sk.set_bone_pose_position(hips,sk.get_bone_pose_position(hips)+parent_basis.inverse()*(Vector3.UP*pelvis_dy))
	if "_impact_elapsed" in actor and actor._impact_elapsed>=0. and Vector2(actor.velocity.x,actor.velocity.z).length()<.20:
		_brace_feet(t,n)
		_probe(n)
	var h:=_floor_point(support[2])
	if h.is_empty():has_q=false;return
	var normal:Vector3=h.normal;var surface:Vector3=h.position
	var raw:float=(support[2]-surface).dot(normal)/normal.y+(0. if "_impact_elapsed" in actor and actor._impact_elapsed>=0. and Vector2(actor.velocity.x,actor.velocity.z).length()<.20 else pelvis_dy)
	# One restricted landing keeps its original V1 hand. Never borrow wall
	# contact from frame history; recheck while free, reset the veto on exit.
	if not palm_blocked:palm_blocked=_blocked_hand_room(surface,normal)
	if palm_blocked:
		has_q=false
		_elbow_solve(clampf(.004-raw,0.,.17))
		return
	var finger_w:=smoothstep(.012,.14,t)*(1.-smoothstep(.82,.98,t/maxf(.001,rig._jump_selector._land_duration)))
	var plant:=smoothstep(.012,.148,t)*(1.-smoothstep(.315,.50,t))
	if maxf(plant,finger_w)>.001:
		var approach:=1.-smoothstep(.07,.13,raw)
		_open_palm(normal,plant,finger_w)
		_limit_wrist(delta)
		_probe(normal)
		h=_floor_point(support[2])
		if h.is_empty():return
		normal=h.normal;surface=h.position
		var gap:float=(support[2]-surface).dot(normal)/normal.y
		_elbow_solve(clampf(.004-.0015*plant-gap,-.075*plant*approach,.17))
		if "_impact_elapsed" in actor and actor._impact_elapsed>=0. and Vector2(actor.velocity.x,actor.velocity.z).length()<.20:
			_probe(normal)
			var real_hit:=_floor_point(support[2])
			if real_hit.is_empty():palm_anchored=false;return
			var hn:Vector3=real_hit.normal
			var real_gap:float=(support[2]-Vector3(real_hit.position)).dot(hn)/hn.y
			if not palm_anchored and t<=.22 and plant>.65 and real_gap<.025:
				palm_anchor=_at(hand);palm_owner=real_hit.collider;palm_anchored=true
			if palm_anchored and is_instance_valid(palm_owner) and real_hit.collider==palm_owner:
				_solve_chain(arm,elbow,hand,(palm_anchor-_at(hand)).slide(hn).limit_length(.065)*plant)
				_probe(hn)
				real_hit=_floor_point(support[2])
				if not real_hit.is_empty() and real_hit.collider==palm_owner:
					real_gap=(support[2]-Vector3(real_hit.position)).dot(hn)/hn.y
					_elbow_solve(clampf(.0025-real_gap,-.025*plant,.045))
			_brace_elbows(t,normal)
	else:
		_limit_wrist(delta)
		_elbow_solve(clampf(.004-raw,0.,.17))

func _limit_wrist(delta:float)->void:
	var q:=_global_rot(hand)
	if has_q:
		var angle:=prior_q.angle_to(q)
		if angle>.00001:q=prior_q.slerp(q,minf(1.,deg_to_rad(890.)*delta/angle)).normalized()
		_set_rot(hand,q)
	prior_q=q;has_q=true
