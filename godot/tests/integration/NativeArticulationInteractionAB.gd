extends SceneTree
# Paired downstream comparison: identical pose samples/camera/seat/steering,
# production rig A vs the gait_apply-only raw fixture B, on the real 55 bones.
const RIG=preload("res://game/player/native_humanoid.gd")
const RAW=preload("res://tests/integration/NativeRawArticulationFixture.gd")
const SET=preload("res://tests/integration/NativeSeatedContactAudit.gd")
const POSE=preload("res://game/interaction/vehicle_seat_pose.gd")
const MARKS=["LeftHand","RightHand","B-handProp.L","B-handProp.R","LeftMiddleProximal","RightMiddleProximal"]
var checks:=0
var failures:=0
var maxima:Dictionary={}
func _initialize()->void:call_deferred("run")
func ck(ok:bool,msg:String)->void:
	checks+=1
	if not ok:
		failures+=1
		if failures<=9:push_error(msg)
func compare(a:Skeleton3D,b:Skeleton3D,key:String,phase:String)->void:
	if not maxima.has(key):maxima[key]=[0.,0.,"",""]
	var result:Array=maxima[key]
	for mark:String in MARKS:
		var ai:=a.find_bone(mark);var bi:=b.find_bone(mark)
		if ai<0 or bi<0:
			ck(false,"missing landmark "+mark);continue
		var xa:=a.global_transform*a.get_bone_global_pose(ai);var xb:=b.global_transform*b.get_bone_global_pose(bi)
		var dist:=xa.origin.distance_to(xb.origin)
		var qa:=xa.basis.orthonormalized().get_rotation_quaternion();var qb:=xb.basis.orthonormalized().get_rotation_quaternion()
		var rq:Quaternion=(qa.inverse()*qb).normalized()
		var angle:=rad_to_deg(2.*atan2(Vector3(rq.x,rq.y,rq.z).length(),absf(rq.w)))
		if dist>result[0]:result[0]=dist;result[2]=phase+"/"+mark
		if angle>result[1]:result[1]=angle;result[3]=phase+"/"+mark
		ck(is_finite(dist) and is_finite(angle),"nonfinite pose")
	maxima[key]=result
func run()->void:
	var a:=SET.Actor.new();a.rig=RIG.new();a.add_child(a.rig)
	var b:=SET.Actor.new();b.rig=RAW.new();b.add_child(b.rig)
	root.add_child(a);root.add_child(b)
	var car:=SET.SeatFixture.new();root.add_child(car)
	var cam:=Camera3D.new();root.add_child(cam);cam.position=Vector3(.32,1.58,2.7);cam.rotation=Vector3(-.12,.1,0.)
	for mode in 4:
		for role:String in ["idle","action","aim"]:
			var name:="prop%d_%s"%[mode,role]
			if not a.rig.has_native_clip(name):continue
			for i in 41:
				var p:Dictionary=a.rig._sample_clip(name,a.rig.native_clip_length(name)*float(i)/40.)
				for actor:CharacterBody3D in [a,b]:
					actor.rig.gait_apply(p)
					actor.rig._equipment_adapter.compose_display(1./60.,actor.rig.skeleton,cam,mode,role!="idle",false,.45 if mode==2 and role=="idle" else 0.)
				compare(a.rig.skeleton,b.rig.skeleton,"equipment",name+"@"+str(i))
	var pa:=POSE.new();var pb:=POSE.new()
	for actor:CharacterBody3D in [a,b]:
		actor.global_position=Vector3(-1.5,0,.7);actor.rotation.y=-1.
	pa.setup(a,car);pb.setup(b,car);pa.begin();pb.begin()
	for i in 91:
		pa.apply(float(i)/90.,false);pb.apply(float(i)/90.,false)
		compare(a.rig.skeleton,b.rig.skeleton,"entry",str(i))
	for i in range(-180,181,3):
		car.wheel_angle=deg_to_rad(float(i));pa.apply(1.,false);pb.apply(1.,false)
		compare(a.rig.skeleton,b.rig.skeleton,"driver",str(i))
	car.wheel_angle=0.
	for i in 91:
		pa.apply(1.-float(i)/90.,true);pb.apply(1.-float(i)/90.,true)
		compare(a.rig.skeleton,b.rig.skeleton,"exit",str(i))
	for tag:String in ["equipment","entry","driver","exit"]:
		if not maxima.has(tag):
			ck(false,"missing case "+tag);continue
		var m:Array=maxima[tag]
		print("A/B ",tag," max ",m[0],"m (",m[2],"), ",m[1]," deg (",m[3],")")
		ck(m[0]<.00015 and m[1]<.15,"downstream grip pose changed in "+tag)
	a.free();b.free();car.free();cam.free()
	print("Interaction/articulation A/B ",checks," checks, ",failures," failures")
	quit(1 if failures>0 else 0)
