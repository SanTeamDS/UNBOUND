extends RefCounted
## Pure pose-space neutral standing overlay for the captured ready stance.
## Keep both shoe transforms at their source contacts while changing pelvis
## height and joint angles. No capsule, world, rig topology or animation asset edits.

var hips := -1
var spine := -1
var neck := -1
var head := -1
var legs: Array[PackedInt32Array] = []
var leg_bones: Array[int] = []
var arms: Array[PackedInt32Array] = []
var fingers := PackedInt32Array()
var finger_weights := PackedFloat32Array()
var parents := PackedInt32Array()
var children: Array[PackedInt32Array] = []
var rest_q: Array[Quaternion] = []
var globals: Array[Transform3D] = []

func configure(sk: Skeleton3D) -> void:
	var size := sk.get_bone_count()
	parents.resize(size)
	children.clear()
	rest_q.clear()
	globals.resize(size)
	for i in size:
		parents[i]=sk.get_bone_parent(i)
		children.append(PackedInt32Array())
		rest_q.append(sk.get_bone_rest(i).basis.orthonormalized().get_rotation_quaternion())
	for i in size:
		if parents[i]>=0:
			children[parents[i]].append(i)
	hips=sk.find_bone("Hips")
	spine=sk.find_bone("Spine")
	neck=sk.find_bone("Neck")
	head=sk.find_bone("Head")
	legs.clear()
	arms.clear()
	fingers.clear()
	finger_weights.clear()
	for side in ["Left","Right"]:
		var leg:=PackedInt32Array()
		for part in ["UpperLeg","LowerLeg","Foot"]:leg.append(sk.find_bone(side+part))
		legs.append(leg)
		var arm:=PackedInt32Array()
		for part in ["UpperArm","LowerArm","Hand"]:arm.append(sk.find_bone(side+part))
		arms.append(arm)
		for digit in ["Thumb","Index","Middle","Ring","Little"]:
			for part in ["Proximal","Intermediate","Distal"]:
				var id:=sk.find_bone(side+digit+part)
				if id>=0:
					fingers.append(id)
					# Relax the claw-like spread of the authored distal and
					# middle joints, without a fully straight "T" hand.
					finger_weights.append(.19 if digit=="Thumb" else (.24 if part=="Proximal" else .48))
	# Only the two leg chains and their ancestors enter the pelvis solve.
	# Keep the driver's original parent-first order.
	leg_bones.clear()
	for leg in legs:
		for joint in leg:
			var bone := joint
			while bone >= 0 and not leg_bones.has(bone):
				leg_bones.append(bone)
				bone = parents[bone]
	leg_bones.sort()

func _fk(i:int,p:Array[Vector3],q:Array[Quaternion],s:Array[Vector3])->void:
	var local:=Transform3D(Basis(q[i]).scaled(s[i]),p[i])
	globals[i]=globals[parents[i]]*local if parents[i]>=0 else local

func _branch(i:int,p:Array[Vector3],q:Array[Quaternion],s:Array[Vector3])->void:
	_fk(i,p,q,s)
	for child in children[i]:_branch(child,p,q,s)

func _quat(i:int)->Quaternion:
	return globals[i].basis.orthonormalized().get_rotation_quaternion()

func _set_global(i:int,rotation:Quaternion,p:Array[Vector3],q:Array[Quaternion],s:Array[Vector3])->void:
	var parent_rotation:=_quat(parents[i]) if parents[i]>=0 else Quaternion.IDENTITY
	q[i]=(parent_rotation.inverse()*rotation).normalized()
	_branch(i,p,q,s)

func _aim(i:int,old_axis:Vector3,new_axis:Vector3,p:Array[Vector3],q:Array[Quaternion],s:Array[Vector3])->void:
	if old_axis.length_squared()<.000001 or new_axis.length_squared()<.000001:return
	_set_global(i,Quaternion(old_axis.normalized(),new_axis.normalized())*_quat(i),p,q,s)

func apply(p:Array[Vector3],q:Array[Quaternion],s:Array[Vector3],strength:float,legs_only:=false)->void:
	var w:=clampf(strength,0.,1.)
	if hips<0 or w<=.00001:return
	for leg in legs:
		if leg.has(-1):return
	if legs_only:
		for i in leg_bones:_fk(i,p,q,s)
	else:
		for i in p.size():_fk(i,p,q,s)
	# Capture original contacts and bend planes before lifting the pelvis.
	var foot_targets:Array[Transform3D]=[]
	var knee_poles:Array[Vector3]=[]
	var sizes:Array[Vector2]=[]
	var original_angle:=0.
	var midpoint:=Vector3.ZERO
	for leg in legs:
		var a:=globals[leg[0]].origin
		var b:=globals[leg[1]].origin
		var c:=globals[leg[2]].origin
		foot_targets.append(globals[leg[2]])
		var direction:Vector3=a.direction_to(c)
		knee_poles.append((b-a)-direction*(b-a).dot(direction))
		sizes.append(Vector2(a.distance_to(b),b.distance_to(c)))
		original_angle+=.5*rad_to_deg((b-a).angle_to(c-b))
		midpoint+=c*.5

	# A split stance is retained; translate the pelvis slightly toward the
	# balance center, instead of sliding either boot. Raise only as far as
	# the more constrained leg allows, leaving soft knees (no lockout).
	var hip:=globals[hips].origin
	var desired_angle:=deg_to_rad(clampf(10.+.17*(original_angle-30.),8.5,12.))
	var z:=clampf(midpoint.z-hip.z,-.055,.055)
	# Find the small sagittal shift which equalizes the available vertical
	# extension of the split stance. Forcing height alone leaves one knee
	# overbent; the other approaches hyper-extension. The iterative
	# correction is bounded to 55 mm and uses no world queries.
	for iteration in 3:
		var rises:=Vector2.ZERO
		var slopes:=Vector2.ZERO
		for i in 2:
			var leg:=legs[i]
			var delta:=globals[leg[0]].origin-foot_targets[i].origin+Vector3(0.,0.,z)
			var length:=sizes[i]
			# Slight left/right asymmetry keeps the stance alive.
			var angle:=desired_angle+deg_to_rad(1.0 if i==0 else -.5)
			var reach_sq:=length.x*length.x+length.y*length.y+2.*length.x*length.y*cos(angle)
			var allowance:=sqrt(maxf(0.,reach_sq-delta.x*delta.x-delta.z*delta.z))
			rises[i]=allowance-delta.y
			slopes[i]=-delta.z/maxf(.001,allowance)
		var gradient:=slopes.x-slopes.y
		if absf(gradient)<.02:break
		z=clampf(z-clampf((rises.x-rises.y)/gradient,-.020,.020),-.055,.055)
	var horizontal:=Vector3(0.,0.,z*w)
	var rise:=.057
	for i in 2:
		var leg:=legs[i]
		var a:=globals[leg[0]].origin+horizontal
		var target:=foot_targets[i].origin
		var length:=sizes[i]
		var angle:=desired_angle+deg_to_rad(1.0 if i==0 else -.5)
		var reach_sq:=length.x*length.x+length.y*length.y+2.*length.x*length.y*cos(angle)
		var delta:=a-target
		var max_height:=sqrt(maxf(0.,reach_sq-delta.x*delta.x-delta.z*delta.z))
		rise=minf(rise,target.y+max_height-a.y)
	var shift:=horizontal+Vector3.UP*(maxf(0.,rise)*w)
	var parent_basis:=globals[parents[hips]].basis if parents[hips]>=0 else Basis.IDENTITY
	p[hips]+=parent_basis.inverse()*shift
	if legs_only:
		for i in leg_bones:_fk(i,p,q,s)
	else:
		_branch(hips,p,q,s)
	for i in 2:
		var leg:=legs[i]
		var a:=globals[leg[0]].origin
		var b:=globals[leg[1]].origin
		var c:=globals[leg[2]].origin
		var target:=foot_targets[i]
		var toward:=a.direction_to(target.origin)
		var d:=a.distance_to(target.origin)
		var pole:=knee_poles[i]-toward*knee_poles[i].dot(toward)
		var lengths:=sizes[i]
		if d<=absf(lengths.x-lengths.y)+.001 or d>=lengths.x+lengths.y or pole.length_squared()<.000001:continue
		var x:=(lengths.x*lengths.x-lengths.y*lengths.y+d*d)/(2.*d)
		var height:=sqrt(maxf(0.,lengths.x*lengths.x-x*x))
		var knee:=a+toward*x+pole.normalized()*height
		_aim(leg[0],b-a,knee-a,p,q,s)
		b=globals[leg[1]].origin
		c=globals[leg[2]].origin
		_aim(leg[1],c-b,target.origin-b,p,q,s)
		# A neutral knee must not take away the source heel/toe roll.
		_set_global(leg[2],target.basis.orthonormalized().get_rotation_quaternion(),p,q,s)

	if legs_only:return
	# Keep the tiny source shoulder and breathing movements. Relax just
	# enough elbow flexion to remove a permanent ready stance.
	for arm in arms:
		if arm.has(-1):continue
		var up:=globals[arm[0]].origin
		var elbow:=globals[arm[1]].origin
		var wrist:=globals[arm[2]].origin
		var wrist_q:=_quat(arm[2])
		var upper:Vector3=up.direction_to(elbow)
		var lower:Vector3=elbow.direction_to(wrist)
		var bend:=lower-upper*lower.dot(upper)
		if bend.length_squared()>.00001:
			var current:=upper.angle_to(lower)
			var relax:=lerpf(current,deg_to_rad(20.+.2*(rad_to_deg(current)-36.)),w*.86)
			var target:=upper*cos(relax)+bend.normalized()*sin(relax)
			_aim(arm[1],lower,target,p,q,s)
			_set_global(arm[2],wrist_q,p,q,s)
	# The authored head is held forward on a bent neck. Improve the neck
	# stack while preserving the original head rotation and eye direction.
	if neck>=0 and head>=0:
		var old:=globals[head].origin-globals[neck].origin
		var head_q:=_quat(head)
		var next:=old.normalized().lerp(Vector3(0.,.97,.24).normalized(),w*.65).normalized()
		_aim(neck,old,next,p,q,s)
		_set_global(head,head_q,p,q,s)
	for i in fingers.size():
		var id:=fingers[i]
		q[id]=q[id].slerp(rest_q[id],w*finger_weights[i]).normalized()
