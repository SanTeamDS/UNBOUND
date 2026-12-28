extends SceneTree
## Full current game controller, actual skinned native rig, autonomous physics
## and render ticks. No direct state writes, staged palm positions, rewinds or
## forecasts. Compare the SAME 3.45 m wall with/without a 50 cm takeoff deck.
const PLAYER=preload("res://game/player/player_controller.gd")
const RIG=preload("res://game/player/native_humanoid.gd")
var stage:=Node3D.new()
var failures:Array[String]=[]
var checks:=0
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:failures.append(label);printerr("FAIL "+label)
func box(at:Vector3,size:Vector3)->StaticBody3D:
	var b:=StaticBody3D.new();b.position=at;b.collision_layer=1
	var c:=CollisionShape3D.new();var sh:=BoxShape3D.new();sh.size=size;c.shape=sh;b.add_child(c);stage.add_child(b);return b
func _initialize()->void:call_deferred("run")
func run()->void:
	root.add_child(stage)
	for r in [[2.88,0.,0.,true],[3.45,.50,.0,true],[3.45,0.,.0,false],[2.88,0.,.12,true]]:
		var got:Dictionary=await scenario(r[0],r[1],r[2])
		var label:="wall %.2f takeoff deck %.2f yaw %.2f"%[r[0],r[1],r[2]]
		print("PARKOUR_ACTUAL ",label," => ",got)
		check(got.jumped,label+": ground-origin jump")
		check(got.caught==bool(r[3]),label+": catch decision")
		if got.caught:
			check(float(got.err)<=.0151 and float(got.slack)>=-.0261,label+": skinned contact near lip and arms reach")
			check(float(got.y)>float(r[1])+.15,label+": actual airborne contact, not a standing prefabricated climb")
			check(got.summit,label+": validated top-out")
	print("PARKOUR ACTUAL ",checks-failures.size(),"/",checks," failures=",failures)
	stage.free();quit(0 if failures.is_empty() else 1)

func scenario(h:float,y0:float,heading:float)->Dictionary:
	var floor_node:=box(Vector3(0,y0-.5,0),Vector3(24.,1.,24.))
	var obstacle:=box(Vector3(0,h*.5,-1.7),Vector3(5.,h,3.4))
	var actor=PLAYER.new()
	actor.position=Vector3(0,y0+.065,3.70);stage.add_child(actor);actor.setup(RIG.new())
	for i in 12:await physics_frame
	actor.set_camera_angles(heading,.28)
	var jumped:=false;var caught:=false;var summit:=false;var err:=99.;var slack:=-99.;var ey:=0.;var highest:=y0
	var max_arm_w:=0.;var closest:=99.;var jump_z:=999.
	for i in 220:
		var jump_now:bool=not jumped and actor.position.z<=1.28
		if jump_now:jumped=true;jump_z=actor.position.z
		actor.set_controls(Vector2(0,-1) if not caught else Vector2.ZERO,Vector2.ZERO,not caught,jump_now,false,false,false,0)
		await physics_frame
		highest=maxf(highest,actor.position.y)
		max_arm_w=maxf(max_arm_w,actor.rig._ledge_grip.overhead)
		if not actor._air_grip.is_empty():closest=minf(closest,float(actor._air_grip.tip_error))
		if not caught and actor._air_grip.get("caught",false):
			caught=true;ey=actor.position.y;err=actor._air_grip.tip_error;slack=actor._air_grip.margin
		if caught and actor._parkour_points.is_empty() and not actor._air_hanging and actor.position.y>=h-.08:
			summit=true;break
		if jumped and not caught and i>132 and actor.grounded:break
	actor.queue_free();floor_node.queue_free();obstacle.queue_free()
	await physics_frame;await physics_frame
	return {"jumped":jumped,"caught":caught,"summit":summit,"err":snappedf(err,.0001),"slack":snappedf(slack,.0001),
		"y":snappedf(ey,.01),"max_y":snappedf(highest,.01),"closest":snappedf(closest,.0001),"arms":snappedf(max_arm_w,.01),"jump_z":snappedf(jump_z,.01)}

