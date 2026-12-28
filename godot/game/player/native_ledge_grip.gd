extends RefCounted
## Bilateral contact layer for the native Kevin rig. Inputs are *observed* world
## contacts, never a request to change gameplay state or to launch a climb.
## No scale/position/length changes: keep authored trunk, legs and root motion.
const SIDES = ["Left", "Right"]
# Farthest middle-finger vertices measured on the accepted skin in distal
# bone space. Unlike a wrist joint these describe the visible fingertip.
const TIP_LOCAL = [Vector3(-.009653,.043379,-.000411), Vector3(.009654,.043379,-.000401)]
const TIP_AXES_LEGACY = [Vector3(-.089498,.977874,.189082),Vector3(.089498,.977870,.189105)]
var sk:Skeleton3D
var chains:Array=[]
var anchors:Array[Vector3]=[Vector3.ZERO,Vector3.ZERO]
var outward:=Vector3.ZERO
var requested:=0.
var caught:=false
var weight:=0.
var engaged:=false
var ledge_front:=Vector3.INF
var wall_point:=Vector3.INF
var wall_n:=Vector3.BACK
var overhead_request:=0.
var overhead:=0.
var grip_mix:=0.
# Representative distal point is measured in each bound skin, not copied
# from a previous character. Old certified points round within 0.01 mm
# to keep the checkpoint's pose and reach bit-for-bit unchanged.
var tip_local:Array[Vector3]=[Vector3.ZERO,Vector3.ZERO]
var tip_samples:Array=[[],[]]
var probes:Array=[[],[]]
var pad_samples:Array=[[],[]]
var head_id:=-1
var previous:Array=[[],[]]
var previous_tip:Array[Vector3]=[Vector3.ZERO,Vector3.ZERO]
var prev_hand_basis:Array[Quaternion]=[Quaternion.IDENTITY,Quaternion.IDENTITY]
var recovery:=0.
# A late recovery may still be visibly different from the live gait.
# Keep the accepted timed release, then rejoin the current motion.
const REJOIN_WAIT:=.12
const REJOIN_FADE:=.20
var _recover_from_grip:=false
var _rejoin_wait:=0.
var _rejoin_elapsed:=0.
var _rejoin_rotations:Array=[[],[]]
var actor:Node3D

func configure(skeleton:Skeleton3D,mesh:MeshInstance3D)->void:
	# Rebinding after a skin swap must never retain old targets or chain IDs.
	chains.clear();probes=[[],[]];pad_samples=[[],[]];previous=[[],[]];tip_local=[Vector3.ZERO,Vector3.ZERO];tip_samples=[[],[]]
	previous_tip=[Vector3.ZERO,Vector3.ZERO];prev_hand_basis=[Quaternion.IDENTITY,Quaternion.IDENTITY]
	requested=0.;caught=false;weight=0.;engaged=false;overhead_request=0.;overhead=0.;grip_mix=0.;recovery=0.;_recover_from_grip=false
	_reset_rejoin()
	ledge_front=Vector3.INF;wall_point=Vector3.INF;outward=Vector3.ZERO;wall_n=Vector3.BACK
	sk=skeleton;actor=null;head_id=-1
	if not is_instance_valid(sk) or not is_instance_valid(mesh) or mesh.mesh==null or mesh.skin==null:return
	head_id=sk.find_bone("Head")
	if head_id<0 or sk.get_parent()==null:return
	actor=sk.get_parent().get_parent() as Node3D
	if actor==null:return
	for s in range(2):
		var side:String=SIDES[s]
		var ids:Dictionary={}
		for n in ["UpperArm","LowerArm","Hand","MiddleProximal","MiddleIntermediate","MiddleDistal","IndexProximal","LittleProximal","UpperLeg","LowerLeg","Foot"]:
			ids[n]=sk.find_bone(side+n)
			if int(ids[n])<0:
				chains.clear();return
		var fingers:Array[int]=[]
		for i in sk.get_bone_count():
			var name:=String(sk.get_bone_name(i))
			if name.begins_with(side) and ("Index" in name or "Middle" in name or "Little" in name or "Ring" in name or "Thumb" in name):
				fingers.append(i)
		ids.fingers=fingers
		chains.append(ids)
	_make_probes(mesh)

# Rest-chain anatomy is independent of exporter bone axis convention.
# Use the actual direction from a distal joint's parent to that joint,
# expressed in the distal bone's own rest coordinates (not world +Y).
func _distal_axis(id:int)->Vector3:
	var par:=sk.get_bone_parent(id)
	if par<0:return Vector3.ZERO
	var t:=sk.get_bone_global_rest(id);var p:=sk.get_bone_global_rest(par)
	if absf(t.basis.determinant())<.000001:return Vector3.ZERO
	var axis:=t.basis.inverse()*(t.origin-p.origin)
	return axis.normalized() if axis.length_squared()>.000001 else Vector3.ZERO

# Skin-based clearance: cardinal extremities of the native fingers and palm.
# They are selected once at setup. No physics raycasts in the visual layer.
func _make_probes(mesh:MeshInstance3D)->void:
	var rows:Dictionary={}
	var extrema:Dictionary={}
	var arrays:Array=[]
	var axes:Dictionary={};var projections:Dictionary={};var points:Dictionary={};var keys:Dictionary={}
	for s in 2:
		var c:Dictionary=chains[s]
		if sk.get_bone_parent(c.MiddleDistal)!=int(c.MiddleIntermediate):
			chains.clear();return
		for id:int in c.fingers:
			if not String(sk.get_bone_name(id)).ends_with("Distal"):continue
			var axis:=_distal_axis(id)
			if axis.length_squared()>.9:axes[id]=axis
		if not axes.has(c.MiddleDistal):
			chains.clear();return
	var bind_bones:=PackedInt32Array()
	for bind in mesh.skin.get_bind_count():
		var id:=sk.find_bone(mesh.skin.get_bind_name(bind))
		if id<0:id=mesh.skin.get_bind_bone(bind)
		bind_bones.append(id if id>=0 and id<sk.get_bone_count() else -1)
	for surf in mesh.mesh.get_surface_count():
		var a:=mesh.mesh.surface_get_arrays(surf)
		arrays.append(a)
		if a[Mesh.ARRAY_VERTEX]==null or a[Mesh.ARRAY_BONES]==null or a[Mesh.ARRAY_WEIGHTS]==null:continue
		var vs:PackedVector3Array=a[Mesh.ARRAY_VERTEX];var bs:PackedInt32Array=a[Mesh.ARRAY_BONES];var ws:PackedFloat32Array=a[Mesh.ARRAY_WEIGHTS]
		if vs.is_empty() or ws.size()!=bs.size() or bs.size()%vs.size()!=0:continue
		@warning_ignore("integer_division")
		var n:int=bs.size()/vs.size()
		if n<1:continue
		for i in vs.size():
			var best:=0
			for k in range(1,n):
				if ws[i*n+k]>ws[i*n+best]:best=k
			var bind:=bs[i*n+best]
			if ws[i*n+best]<=.0001 or bind<0 or bind>=bind_bones.size():continue
			var id:=bind_bones[bind]
			if id<0:continue
			var side:=0 if String(sk.get_bone_name(id)).begins_with("Left") else 1
			if id!=chains[side].Hand and not id in chains[side].fingers:continue
			var v:=mesh.skin.get_bind_pose(bind)*vs[i]
			# Indices are local to each surface. A finger split across glove
			# materials needs the surface AND index for each individual extreme.
			var key:=Vector2i(surf,i)
			if axes.has(id):
				var projection:float=v.dot(axes[id])
				if projection>float(projections.get(id,-INF)):
					projections[id]=projection;points[id]=v;keys[id]=key
			if not rows.has(id):
				rows[id]=[side,v,v,v,v,v,v]
				extrema[id]=[key,key,key,key,key,key]
			for k in range(3):
				if v[k]<rows[id][1+2*k][k]:rows[id][1+2*k]=v;extrema[id][2*k]=key
				if v[k]>rows[id][2+2*k][k]:rows[id][2+2*k]=v;extrema[id][1+2*k]=key
	# Preserve the exact certified old hand points/pad sequence only if
	# both their observed geometry and anatomical rest axes still agree.
	var legacy:Array[bool]=[false,false]
	for s in 2:
		var mid:int=chains[s].MiddleDistal
		if not points.has(mid):
			chains.clear();return
		var candidate:Vector3=rows[mid][4]
		var legacy_axis:Vector3=TIP_AXES_LEGACY[s]
		legacy[s]=candidate.distance_to(TIP_LOCAL[s])<=.00001 and Vector3(axes[mid]).distance_to(legacy_axis)<.0003
		tip_local[s]=TIP_LOCAL[s] if legacy[s] else points[mid]
	# For a different rig, add the real anatomical extremum to the old
	# Cartesian support directions; only one additional point per digit.
	for id in points:
		var s:int=rows[id][0]
		if legacy[s]:continue
		if not extrema[id].has(keys[id]):
			extrema[id].append(keys[id]);rows[id].append(points[id])
	for id in rows:
		var row:Array=rows[id];probes[row[0]].append([id,row.slice(1)])
	for id in extrema:
		if not String(sk.get_bone_name(id)).ends_with("Distal"):continue
		var used:Dictionary={};var side:int=rows[id][0]
		for key:Vector2i in extrema[id]:
			if used.has(key):continue
			used[key]=true
			var a:Array=arrays[key.x]
			var pts:PackedVector3Array=a[Mesh.ARRAY_VERTEX];var ids:PackedInt32Array=a[Mesh.ARRAY_BONES];var wts:PackedFloat32Array=a[Mesh.ARRAY_WEIGHTS]
			@warning_ignore("integer_division")
			var n:int=ids.size()/pts.size()
			var names:=PackedInt32Array();var weights:=PackedFloat32Array();var local:=PackedVector3Array()
			var valid:=true
			for j in n:
				var k:=key.y*n+j;var w:=wts[k]
				if w<.0001:continue
				var bind:=ids[k]
				if bind<0 or bind>=bind_bones.size() or bind_bones[bind]<0:
					valid=false;break
				names.append(bind_bones[bind]);weights.append(w);local.append(mesh.skin.get_bind_pose(bind)*pts[key.y])
			if valid and not names.is_empty():
				var sample:Array=[names,weights,local,key.x,key.y]
				pad_samples[side].append(sample)
				if not legacy[side] and id==chains[side].MiddleDistal and keys[id]==key:
					tip_samples[side]=sample
	# No unseen representative can stand in for a missing weighted digit.
	for s in 2:
		if pad_samples[s].is_empty() or (not legacy[s] and tip_samples[s].is_empty()):
			chains.clear();return

func _pads(s:int)->PackedVector3Array:
	var pts:=PackedVector3Array();var bones:Dictionary={}
	for p in pad_samples[s]:
		var v:=Vector3.ZERO
		for i in p[0].size():
			var id:int=p[0][i]
			if not bones.has(id):bones[id]=_bone(id)
			v+=(bones[id]*p[2][i])*p[1][i]
		pts.append(v)
	return pts
func set_wall(n:Vector3,w:float,p:Vector3)->void:
	overhead_request=clampf(w,0.,1.)
	if overhead_request>.0001 and n.length_squared()>.8:
		wall_n=n.normalized();wall_point=p;engaged=true

func set_contact(l:Vector3,r:Vector3,n:Vector3,w:float,is_caught:bool,front:Vector3)->void:
	requested=clampf(w,0.,1.);caught=is_caught and requested>0.
	if caught:_recover_from_grip=true
	if requested>.0001 and n.length_squared()>.8:
		anchors[0]=l;anchors[1]=r;outward=n.normalized();engaged=true
		ledge_front=front if front.is_finite() else (l+r)*.5+outward*.037-Vector3.UP*.009

func _bone(i:int)->Transform3D:
	return sk.global_transform*sk.get_bone_global_pose(i)
func _tip(s:int,c:Dictionary)->Vector3:
	if not tip_samples[s].is_empty():
		var p:Array=tip_samples[s]
		var v:=Vector3.ZERO
		for i in p[0].size():v+=(_bone(p[0][i])*p[2][i])*p[1][i]
		return v
	return _bone(c.MiddleDistal)*tip_local[s]
func get_chains()->Array:
	var result:Array=[]
	for s in range(chains.size()):
		var c:Dictionary=chains[s]
		var a:=_bone(c.UpperArm).origin;var e:=_bone(c.LowerArm).origin;var w:=_bone(c.Hand).origin
		var m:=_bone(c.MiddleProximal).origin;var i:=_bone(c.MiddleIntermediate).origin;var d:=_bone(c.MiddleDistal).origin
		var tip:=_tip(s,c)
		# Use chord lengths, including the actual distal geometry; the reach
		# is an upper bound, not a substitute for validating fingertip contact.
		var length:=a.distance_to(e)+e.distance_to(w)+w.distance_to(m)+m.distance_to(i)+i.distance_to(d)+d.distance_to(tip)
		result.append({"side":SIDES[s],"shoulder":a,"length":length,"hand":tip,"wrist":w,"pads":_pads(s)})
	return result

func _set_world(i:int,q:Quaternion)->void:
	var parent:=sk.get_bone_parent(i)
	var frame:Basis=sk.global_basis*sk.get_bone_global_pose(parent).basis
	sk.set_bone_pose_rotation(i,(frame.orthonormalized().get_rotation_quaternion().inverse()*q).normalized())

func _orient_segment(i:int,child:int,want:Vector3,influence:float)->void:
	var t:=_bone(i);var old:=_bone(child).origin-t.origin;var dest:=want-t.origin
	if old.length_squared()<.000001 or dest.length_squared()<.000001:return
	var swing:=Quaternion(old.normalized(),dest.normalized())
	var q:=t.basis.orthonormalized().get_rotation_quaternion()
	_set_world(i,q.slerp((swing*q).normalized(),influence))

func _frame(heading:Vector3,thumb:Vector3)->Basis:
	var z:=heading.normalized()
	var x:Vector3=thumb.slide(z).normalized()
	if x.length_squared()<.2:x=Vector3.UP.cross(z).normalized()
	return Basis(x,z.cross(x).normalized(),z)

func _arm(s:int,alpha:float)->void:
	var c:Dictionary=chains[s]
	var shoulder:=_bone(c.UpperArm).origin
	var elbow:=_bone(c.LowerArm).origin
	var wrist:=_bone(c.Hand).origin
	var a:=shoulder.distance_to(elbow);var b:=elbow.distance_to(wrist)
	var n:=outward if not outward.is_zero_approx() else wall_n
	if overhead>.01:n=wall_n.slerp(n,grip_mix).normalized()
	var limb_length:=a+b+.265
	var up_target:=shoulder+(Vector3.UP*.96-n*.28).normalized()*(limb_length*.99)
	var reach_point:Vector3=up_target.lerp(anchors[s]+n*.005+Vector3.UP*.004,grip_mix)
	if not caught and grip_mix<.99:
		# Keep the rising hands outside the head en route to an overhead hold.
		reach_point+=(-1. if s==0 else 1.)*Vector3.UP.cross(n)*(.028*(1.-grip_mix))
	var axial:=reach_point-shoulder
	if axial.length_squared()<.001:return
	var reach_dir:=axial.normalized()
	var lateral:=Vector3.UP.cross(n).normalized()
	if lateral.length_squared()<.5:return
	# At full reach the hand extends in line with the arm. As the chest rises
	# above the lip the palm rolls naturally onto the top, like a shelf grip.
	var thumb:=lateral if s==0 else -lateral
	var contact_dir:=(-n+Vector3.UP*.10+thumb*.44).normalized()
	var shelf:=smoothstep(-.47,-.04,shoulder.y-reach_point.y)*grip_mix
	var hand_dir:=reach_dir.slerp(contact_dir,shelf*.94).normalized()
	# When the chest crosses the ledge, shift the load across the palm:
	# fingertip first, fingers OVER the edge next, palm bearing on the top.
	# Holding a fingertip at the near lip all the way would force the wrist
	# backwards through the chest. Contact transfers, the ledge does not move.
	if caught:
		reach_point+=n*.011+(-n+thumb*.05)*(.145*shelf)+Vector3.UP*(.015+.009*shelf)
	# Relax the strongly curled fingers from the running/jump source;
	# keep a little native knuckle flex once supported on the lip.
	for finger in c.fingers:
		var rest:=sk.get_bone_rest(finger).basis.orthonormalized().get_rotation_quaternion()
		var q:=sk.get_bone_pose_rotation(finger)
		sk.set_bone_pose_rotation(finger,q.slerp(rest,alpha*lerpf(.97,.80,shelf)))
	var original_wrist:=_bone(c.Hand)
	var tip:=_tip(s,c)
	var span:=wrist.distance_to(tip)
	# If reaching obliquely, the thumb side of a flat hand can pass through
	# the cheek. Rotate the hand around its planted fingertips, placing
	# the wrist laterally outboard, rather than moving the contact itself.
	var head:=_bone(head_id).origin+Vector3.UP*.096
	for guard in 3:
		var trial:=reach_point-hand_dir*span
		var near:=Geometry3D.get_closest_point_to_segment(head,trial,reach_point)
		var deficit:=.186-head.distance_to(near)
		if deficit<0.:break
		hand_dir=(reach_point-(trial-thumb*(deficit+.045))).normalized()
	var local_frame:=_frame(tip-wrist,_bone(c.IndexProximal).origin-_bone(c.LittleProximal).origin)
	var dest_frame:=_frame(hand_dir,thumb)
	var hand_basis:Quaternion=(dest_frame*local_frame.transposed()*original_wrist.basis.orthonormalized()).get_rotation_quaternion()
	var wrist_target:=reach_point-hand_dir*span
	var toward:=wrist_target-shoulder
	if toward.length_squared()<.000001:return
	var axis:=toward.normalized()
	var dist:=clampf(toward.length(),absf(a-b)+.002,a+b-.0004)
	var target:=shoulder+axis*dist
	var along:=clampf((a*a-b*b+dist*dist)/(2.*dist),-a,a)
	var height:=sqrt(maxf(0.,a*a-along*along))
	# Keep elbows on the outside of each arm and below the ledge. Using a
	# stable character-side pole avoids 180-degree flips at full extension.
	var pole:=(-thumb*1.30+n*.15+Vector3.DOWN*.26).slide(axis)
	if pole.length_squared()<.001:pole=(elbow-shoulder).slide(axis)
	if pole.length_squared()<.001:return
	var want_elbow:=shoulder+axis*along+pole.normalized()*height
	_orient_segment(c.UpperArm,c.LowerArm,want_elbow,alpha)
	_orient_segment(c.LowerArm,c.Hand,target,alpha)
	var q0:=_bone(c.Hand).basis.orthonormalized().get_rotation_quaternion()
	_set_world(c.Hand,q0.slerp(hand_basis,alpha))
	
# Solve a small wrist translation without stretching; preserve current hand
# orientation and elbow bend. Used only for contact mesh clearance.
func _nudge(s:int,delta:Vector3)->void:
	if delta.length_squared()<.000001:return
	var c:Dictionary=chains[s];var t:=_bone(c.Hand)
	var a:=_bone(c.UpperArm).origin;var e:=_bone(c.LowerArm).origin
	var b:=a.distance_to(e);var d:=e.distance_to(t.origin)
	var goal:=t.origin+delta;var axis:Vector3=(goal-a).normalized()
	var length:=clampf(goal.distance_to(a),absf(b-d)+.001,b+d-.0002)
	var tangent:=(e-a).slide(axis)
	if tangent.length_squared()<.00003:tangent=(-sk.global_basis.x if s==0 else sk.global_basis.x).slide(axis)
	if tangent.length_squared()<.00003:return
	var k:float=clampf((b*b-d*d+length*length)/(2.*length),-b,b)
	_orient_segment(c.UpperArm,c.LowerArm,a+axis*k+tangent.normalized()*sqrt(maxf(0.,b*b-k*k)),1.)
	_orient_segment(c.LowerArm,c.Hand,a+axis*length,1.)
	_set_world(c.Hand,t.basis.orthonormalized().get_rotation_quaternion())

func _clear_hand(s:int,front:Vector3,n:Vector3)->void:
	if not front.is_finite():return
	for pass_id in 2:
		var need_out:=0.;var need_up:=0.;var need_diag:=0.
		for group in probes[s]:
			var t:=_bone(group[0])
			for v:Vector3 in group[1]:
				var pos:=t*v
				var x:float=-(pos-front).dot(n)+.002
				var y:=front.y-pos.y+.002
				if x<=0. or y<=0.:continue
				need_out=maxf(need_out,x);need_up=maxf(need_up,y);need_diag=maxf(need_diag,minf(x,y)*1.414214)
		if need_out<.001:break
		var correction:Vector3=n*need_out if need_out<need_up else Vector3.UP*need_up
		if need_diag<correction.length():correction=(n+Vector3.UP).normalized()*need_diag
		_nudge(s,correction)

# Bound the *visible* precontact movement. Local angular limits alone do
# not bound the tip when all three joints turn together. Interpolate the
# joint chain from its last displayed pose until the skin's middle tip
# is within this frame's distance budget. Collision/physics never waits
# for a canned marker: a miss remains a miss if the hand cannot get there.
func _remember()->void:
	for s in range(chains.size()):
		var c:Dictionary=chains[s]
		previous[s]=[sk.get_bone_pose_rotation(c.UpperArm),sk.get_bone_pose_rotation(c.LowerArm),sk.get_bone_pose_rotation(c.Hand)]
		previous_tip[s]=actor.to_local(_tip(s,c))
		prev_hand_basis[s]=(actor.global_basis.inverse()*_bone(c.Hand).basis).orthonormalized().get_rotation_quaternion()

# Redirect the open reach around the cheek and raised knee. This small
# guard runs before the catch only: it cannot move a planted target.
func _route_clear(s:int)->void:
	var c:Dictionary=chains[s]
	var side_axis:Vector3=actor.global_basis.x.normalized()*(1. if s==1 else -1.)
	var head:=_bone(head_id).origin+Vector3.UP*.096
	var knee:=_bone(c.LowerLeg).origin
	var hip:=_bone(c.UpperLeg).origin
	var foot:=_bone(c.Foot).origin
	var leg_segments:=[[hip.lerp(knee,.40),knee,.095],[knee,foot,.078]]
	var shift:=0.
	for group in probes[s]:
		var t:=_bone(group[0])
		# Six directional skin extrema per digit provide conservative clearance.
		for v:Vector3 in group[1]:
			var p:=t*v
			var d:=p-head
			if absf(d.y)<.129 and d.length_squared()<.045:
				var off:=d-side_axis*d.dot(side_axis)-Vector3.UP*d.y
				var head_slice:=1.-pow(d.y/.129,2.)-off.length_squared()/(.141*.141)
				if head_slice>0.:shift=maxf(shift,.117*sqrt(head_slice)-d.dot(side_axis)+.005)
			for seg in leg_segments:
				var axis_pt:=Geometry3D.get_closest_point_to_segment(p,seg[0],seg[1])
				var kd:=p-axis_pt
				var dep:float=kd.dot(side_axis)
				var rest:float=kd.length_squared()-dep*dep
				var rad:float=seg[2]
				if dep>-.04 and rest<rad*rad:shift=maxf(shift,sqrt(maxf(0.,rad*rad-rest))-dep+.005)
	if shift>.001:_nudge(s,side_axis*minf(shift,.115))

func _rate(s:int,dt:float)->void:
	if previous[s].size()!=3 or dt<=0.:return
	var c:Dictionary=chains[s]
	var q:Quaternion=_bone(c.Hand).basis.orthonormalized().get_rotation_quaternion()
	var before:Quaternion=(actor.global_basis*Basis(prev_hand_basis[s])).orthonormalized().get_rotation_quaternion()
	var goal:=actor.to_local(_tip(s,c))
	var angle:=before.angle_to(q)
	if angle>dt*16.:_set_world(c.Hand,before.slerp(q,dt*16./angle))
	var limited:=previous_tip[s].move_toward(goal,8.*dt+.002)
	var w:=actor.to_global(limited)-_tip(s,c)
	_nudge(s,w)
	
func _reset_rejoin()->void:
	_rejoin_wait=0.;_rejoin_elapsed=0.;_rejoin_rotations=[[],[]]

# Never expose a fast moving authored frame simply because a minimum
# timeout elapsed. A seamless return requires actual pose convergence.
func _can_rejoin(dt:float)->bool:
	for s in 2:
		if previous[s].size()!=3:continue
		var c:Dictionary=chains[s]
		if previous_tip[s].distance_to(actor.to_local(_tip(s,c)))>8.*dt+.002:return false
		for i in 3:
			var id:int=[c.UpperArm,c.LowerArm,c.Hand][i]
			if sk.get_bone_pose_rotation(id).angle_to(previous[s][i])>22.*dt:return false
	return true

# Bounded fallback if two independently animated arms have not converged:
# unwind the final local rotation differences relative to the live source
# pose, not old world targets. No old wall or support position is retained.
func _rejoin(s:int)->void:
	var c:Dictionary=chains[s]
	var ids:Array=[c.UpperArm,c.LowerArm,c.Hand]
	var alpha:=1.-smoothstep(0.,REJOIN_FADE,_rejoin_elapsed)
	if _rejoin_rotations[s].is_empty():
		for i in 3:
			var q:=sk.get_bone_pose_rotation(ids[i])
			_rejoin_rotations[s].append((previous[s][i]*q.inverse()).normalized() if previous[s].size()==3 else Quaternion.IDENTITY)
	for i in 3:
		var q:=sk.get_bone_pose_rotation(ids[i])
		var offset:=Quaternion.IDENTITY.slerp(_rejoin_rotations[s][i],alpha)
		sk.set_bone_pose_rotation(ids[i],(offset*q).normalized())

func apply(dt:float,phase:float)->void:
	if chains.size()!=2:return
	if not engaged:
		_remember();return
	overhead=move_toward(overhead,overhead_request,dt*7.)
	var release:=1.-smoothstep(.59,.72,phase) if caught else 1.
	var desired:=maxf(overhead,requested)*release
	weight=move_toward(weight,desired,dt*(16. if desired>=weight else 13.))
	# Even when an edge is not present, a ground-origin jump near a real
	# wall raises both arms. It never writes a grip to the controller.
	var want_mix:=requested if overhead>.001 else (1. if requested>.001 else grip_mix)
	grip_mix=move_toward(grip_mix,want_mix,dt*10.) if overhead>.001 else want_mix
	if caught and phase>.805 and phase<.95:
		# The original sport clip brushes the left glove through the bent
		# knee at ~.87. Keep its wrist rotation and clear that one beat.
		var spread:=smoothstep(.805,.85,phase)*(1.-smoothstep(.89,.95,phase))
		_nudge(0,outward.cross(Vector3.UP)*(.085*spread))
	# Keep the rate-limited arm release through the descending/landing
	# blend. The former .22 s timer could end on the steepest crouch frame
	# and expose an unfiltered authored wrist a half-metre away. No plane
	# is retained by this timer: clearance still requires a current face.
	if weight>.0001:
		recovery=.8
		if _rejoin_wait>0. or _rejoin_elapsed>0.:_reset_rejoin()
	else:recovery=maxf(0.,recovery-dt)
	var ending:=weight<.0001 and recovery<=0.
	var fade:=ending and _recover_from_grip and _rejoin_wait>=REJOIN_WAIT
	if ending and (not _recover_from_grip or (not fade and _can_rejoin(dt)) or (fade and _rejoin_elapsed>=REJOIN_FADE)):
		if requested<.0001 and overhead<.0001:engaged=false;grip_mix=0.
		_recover_from_grip=false;_reset_rejoin()
		_remember();return
	var front:=Vector3.INF;var normal:=Vector3.ZERO
	if requested>.0001:front=ledge_front;normal=outward
	else:
		var parent:=actor.get_parent()
		if parent and parent.has_method("get_native_wall_contact"):
			var plane:Dictionary=parent.call("get_native_wall_contact")
			if not plane.is_empty():front=plane.point;normal=-Vector3(plane.into)
		if not front.is_finite() and wall_point.is_finite() and overhead_request>.001:
			front=Vector3(wall_point.x,sk.global_position.y+4.,wall_point.z);normal=wall_n
	for s in range(2):
		var alpha:=weight
		if caught and s==1:alpha*=1.-smoothstep(.59,.69,phase)
		if alpha>.0001:_arm(s,alpha)
		if front.is_finite():_clear_hand(s,front,normal)
		if fade:_rejoin(s)
		else:_rate(s,dt)
		if not caught and alpha>.001:_route_clear(s)
		if front.is_finite():_clear_hand(s,front,normal)
	if fade:_rejoin_elapsed+=dt
	elif ending:_rejoin_wait+=dt
	sk.force_update_all_bone_transforms()
	_remember()
