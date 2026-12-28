extends "res://tests/integration/NativeSeatCabinR4PoseDriver.gd"
## Test-only passive witness for the last posed frame before the real handoff.
var last_root:=Vector3.INF
var last_camera:=Transform3D.IDENTITY
var last_joints:=PackedVector3Array()
var previous_exit_root:=Vector3.INF
var max_final_step:=0.
const POINTS=["Hips","LeftFoot","RightFoot","Head","LeftHand","RightHand"]
func apply(t:float,exiting:bool)->void:
	super(t,exiting)
	if exiting:
		if previous_exit_root.is_finite() and t<.16:max_final_step=maxf(max_final_step,previous_exit_root.distance_to(p.global_position))
		previous_exit_root=p.global_position
	else:previous_exit_root=Vector3.INF
	if exiting and t<=0.000001:
		last_root=p.global_position
		last_camera=p.camera.global_transform
		last_joints=PackedVector3Array()
		for n:String in POINTS:last_joints.append(world(n))
