extends SceneTree
# Isolated actual actor/seat choreography. The proxy supplies the exact Sport97
# anchor contract and a driven visual rim; it does not simulate or modify a car.
const RIG=preload("res://game/player/native_humanoid.gd")
const SEAT=preload("res://game/interaction/vehicle_seat_pose.gd")
const PROFILE=preload("res://game/interaction/SportSeatProfile.gd")
const RIM=preload("res://game/interaction/steering_contact_frame.gd")
class Actor extends CharacterBody3D:
	var rig:Node3D
class SeatFixture extends Node3D:
	var profile:=PROFILE.new()
	var wheel_angle:=0.
	func get_anchor(key:StringName)->Transform3D:
		var frame:Transform3D=profile.get_anchor(key)
		if key==&"wheel_grip_l" or key==&"wheel_grip_r":
			var grip:=Vector3(-.158 if key==&"wheel_grip_l" else .158,.022,.012)
			frame.origin=PROFILE.WHEEL_CENTER+Basis(Vector3.RIGHT,PROFILE.WHEEL_TILT)*Basis(Vector3.BACK,wheel_angle)*grip
		return global_transform*frame
var failures:=0
var checks:=0
var worst:=0.
var total:=0.
var probes:=0
var worst_case:=""
func ck(ok:bool,what:String)->void:
	checks+=1
	if not ok:
		failures+=1
		if failures<=9:push_error(what)
func _initialize()->void:call_deferred("run")
func run()->void:
	var p:=Actor.new();p.rig=RIG.new();p.add_child(p.rig)
	var car:=SeatFixture.new();root.add_child(car);root.add_child(p)
	car.rotation.y=.27;p.global_position=car.to_global(Vector3(-1.5,0,.7));p.rotation.y=-1.
	var anim:=SEAT.new();anim.setup(p,car);anim.begin()
	for i in 91:
		anim.apply(float(i)/90.,false)
		ck(anim.world("Hips").is_finite() and anim.world("LeftMiddleProximal").is_finite(),"entry bones invalid")
	for deg_i in range(-180,181,2):
		car.wheel_angle=deg_to_rad(float(deg_i));anim.apply(1.,false)
		var anchors:=RIM.sample(car.to_local(car.get_anchor("wheel_grip_l").origin),car.to_local(car.get_anchor("wheel_grip_r").origin))
		var l:=car.to_local(anim.world("LeftMiddleProximal"))
		var r:=car.to_local(anim.world("RightMiddleProximal"))
		ck(l.x<r.x,"anatomical groups crossed at %d deg"%deg_i)
		for j in 2:
			var err:float=(l if j==0 else r).distance_to(anchors[j])
			total+=err;probes+=1
			if err>worst:
				worst=err
				worst_case="%s %ddeg"%["L" if j==0 else "R",deg_i]
	car.wheel_angle=0.
	for i in 91:
		anim.apply(1.-float(i)/90.,true)
		ck(anim.world("Hips").is_finite() and anim.world("RightMiddleProximal").is_finite(),"exit bones invalid")
	ck(worst<.025,"native hand off Sport97 rim by %.4f m (%s)"%[worst,worst_case])
	print("Native seat sweep: ",checks," checks, ",failures," failures. Sport97 anatomic grip samples ",probes,", avg error ",total/maxi(1,probes),"m, max ",worst,"m ",worst_case)
	p.free();car.free()
	quit(1 if failures>0 else 0)
