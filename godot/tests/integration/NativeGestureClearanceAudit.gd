extends SceneTree
# Real tracks and native body. No vehicle physics, camera, firing, or graphic simulation.
const RIG=preload("res://game/player/native_humanoid.gd")
const CLEAR=preload("res://game/player/native_gesture_clearance.gd")
const SWAP=preload("res://game/player/native_equipment_props.gd")
var failures:=0
var checks:=0
var changed:=0
var tight_before:=INF
var tight_after:=INF
var max_gain:=0.0
func ck(ok:bool,msg:String)->void:
	checks+=1
	if not ok:
		failures+=1
		if failures<=9:push_error(msg)
func _initialize()->void:call_deferred("run")
func distances(sk:Skeleton3D,c:RefCounted)->PackedFloat32Array:
	var center:=sk.get_bone_global_pose(c.head).origin+Vector3.UP*.096
	var out:=PackedFloat32Array()
	for i in 2:
		var w:=sk.get_bone_global_pose(c.hands[i]).origin
		var m:=sk.get_bone_global_pose(c.fingers[i]).origin
		out.append(Geometry3D.get_closest_point_to_segment(center,w,m).distance_to(center))
	return out
func run()->void:
	var r:=RIG.new();root.add_child(r)
	var sk:Skeleton3D=r.skeleton
	var clear:=CLEAR.new();clear.setup(sk)
	for name:String in ["prop0_action","prop3_action","prop3_idle"]:
		ck(r.has_native_clip(name),"missing native clip "+name)
		if not r.has_native_clip(name):continue
		for i in 73:
			var pose:Dictionary=r._sample_clip(name,r.native_clip_length(name)*float(i)/72.)
			r.gait_apply(pose)
			var before:=distances(sk,clear)
			var wr:Array[Quaternion]=[sk.get_bone_pose_rotation(clear.hands[0]),sk.get_bone_pose_rotation(clear.hands[1])]
			clear.apply(sk)
			var after:=distances(sk,clear)
			for side in 2:
				tight_before=minf(tight_before,before[side])
				tight_after=minf(tight_after,after[side])
				var gain:=after[side]-before[side]
				if gain>.00005:changed+=1
				max_gain=maxf(max_gain,gain)
				ck(gain>=-.00002,"clearance worsened on "+name)
				var unchanged:=wr[side].is_equal_approx(sk.get_bone_pose_rotation(clear.hands[side]))
				ck(unchanged,"native wrist/grip changed")
				if before[side]>.1551:ck(absf(gain)<.00003,"unrelated pose changed")
	# Analytic fixtures include the near-collinear case even if current source
	# gestures are already clear and consequently need zero correction.
	for k in range(-10,11):
		var origin:=Vector3(.22,.0,0.)
		var target:=Vector3(float(k)*.004,.34,.02);var center:=Vector3(0,.37,.025)
		var rot:=CLEAR.swing(origin,target,center,.155,Vector3.RIGHT)
		var next:=origin+rot*(target-origin)
		ck(next.distance_to(center)>=target.distance_to(center)-.00002,"analytic fixture clearance")
		ck(absf(next.distance_to(origin)-target.distance_to(origin))<.00002,"segment length")
	r.free()
	print("Gesture audit: ",checks," checks, ",failures," failures. Corrected sides/frames=",changed,", min palm proxy ",tight_before,"m -> ",tight_after,"m; best gain ",max_gain,"m")
	quit(1 if failures>0 else 0)
