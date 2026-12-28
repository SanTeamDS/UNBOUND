extends RefCounted
## Purely cosmetic, bounded shoulder clearance on the bare-hand/short-item
## source gestures. Preserve authored joint lengths, hand pose and all sockets.
var head:=-1
var upper:=PackedInt32Array()
var hands:=PackedInt32Array()
var fingers:=PackedInt32Array()

func setup(sk:Skeleton3D)->void:
	head=sk.find_bone("Head")
	upper.clear();hands.clear();fingers.clear()
	for side:String in ["Left","Right"]:
		upper.append(sk.find_bone(side+"UpperArm"))
		hands.append(sk.find_bone(side+"Hand"))
		fingers.append(sk.find_bone(side+"MiddleProximal"))

static func swing(origin:Vector3,limb:Vector3,center:Vector3,radius:float,outer:Vector3)->Quaternion:
	var v:=center-origin
	var w:=limb-origin
	var a:=v.length();var b:=w.length()
	if minf(a,b)<.00001 or limb.distance_squared_to(center)>=radius*radius:
		return Quaternion.IDENTITY
	var current:=v.angle_to(w)
	var wanted:=acos(clampf((a*a+b*b-radius*radius)/(2.*a*b),-1.,1.))
	var angle:=clampf(wanted-current,0.,deg_to_rad(11.))
	if angle<.00001:return Quaternion.IDENTITY
	var axle:=v.cross(w)
	if axle.length_squared()<.0000001:axle=v.cross(outer)
	return Quaternion(axle.normalized(),angle) if axle.length_squared()>.0000001 else Quaternion.IDENTITY

func apply(sk:Skeleton3D)->void:
	if head<0 or upper.size()!=2:return
	# Match the existing parkour contact proxy on this native human skeleton.
	var center:=sk.get_bone_global_pose(head).origin+Vector3.UP*.096
	for side in 2:
		var arm:=upper[side];var hand:=hands[side];var finger:=fingers[side]
		if mini(arm,mini(hand,finger))<0:continue
		var pivot:=sk.get_bone_global_pose(arm).origin
		var wrist:=sk.get_bone_global_pose(hand).origin
		var knuckle:=sk.get_bone_global_pose(finger).origin
		var closest:=Geometry3D.get_closest_point_to_segment(center,wrist,knuckle)
		var outer:=sk.get_bone_global_pose(upper[1-side]).origin.direction_to(pivot) if upper[1-side]>=0 else Vector3.RIGHT
		var rot:=swing(pivot,closest,center,.155,outer)
		if rot.is_equal_approx(Quaternion.IDENTITY):continue
		var adjusted:=Geometry3D.get_closest_point_to_segment(center,pivot+rot*(wrist-pivot),pivot+rot*(knuckle-pivot))
		if adjusted.distance_squared_to(center)<=closest.distance_squared_to(center):continue
		var pb:=sk.get_bone_global_pose(sk.get_bone_parent(arm)).basis.orthonormalized().get_rotation_quaternion()
		sk.set_bone_pose_rotation(arm,(pb.inverse()*rot*pb*sk.get_bone_pose_rotation(arm)).normalized())
