extends SceneTree
const PLAYER = preload("res://game/player/player_controller.gd")
const RIG = preload("res://game/player/native_humanoid.gd")
var actor:CharacterBody3D
var stage:Node3D
var out:FileAccess
var sk:Skeleton3D
var frame_idx:=0
func _initialize()->void: call_deferred("run")
func box(pos:Vector3,size:Vector3)->void:
 var b:=StaticBody3D.new();b.collision_layer=33
 var c:=CollisionShape3D.new();var sh:=BoxShape3D.new();sh.size=size;c.shape=sh;b.add_child(c);b.position=pos;stage.add_child(b)
func v3(v:Vector3)->Array:return [v.x,v.y,v.z]
func tick_route(label:String,num:int,move:Vector2,sprint:bool)->void:
 actor.set_controls(move,Vector2.ZERO,sprint,false,false,false,false,0)
 var pstart:=Engine.get_physics_frames()
 while Engine.get_physics_frames()-pstart<num:
  await process_frame
  frame_idx+=1
  var pose:Dictionary={}
  for n in ["Hips","Head","LeftHand","RightHand","LeftMiddleDistal","RightMiddleDistal","LeftFoot","RightFoot"]:
   var id:=sk.find_bone(n);pose[n]=v3(sk.to_global(sk.get_bone_global_pose(id).origin)-actor.global_position)
  var marks:Array=[]
  for f in actor.rig._gait._contact.feet:
   marks.append({"heel":v3(sk.to_global(sk.get_bone_global_pose(f.ankle)*f.heel_local)),"ball":v3(sk.to_global(sk.get_bone_global_pose(f.toe)*f.ball_local)),"ball_active":f.ball,"locked":f.locked,"confidence":f.confidence})
  out.store_line(JSON.stringify({"label":label,"frame":frame_idx,"physics":Engine.get_physics_frames(),"root":v3(actor.global_position),"v":v3(actor.velocity),"grounded":actor.grounded,"state":actor.rig._state_key,"clip":actor.rig.current_clip,"phase":actor.rig.get_motion_phase(),"gait_speed":actor.rig._gait._last_speed,"contacts":actor.rig.get_foot_contacts(),"pose":pose,"marks":marks,"lowest_sole":sk.global_position.y+actor.rig._floor.lowest_sole(sk),"yaw":actor.rotation.y}))
func run()->void:
 var args:=OS.get_cmdline_user_args()
 out=FileAccess.open(args[0],FileAccess.WRITE)
 stage=Node3D.new();root.add_child(stage);box(Vector3(0,-.5,0),Vector3(120,1,160));box(Vector3(0,1.3,-8),Vector3(5,2.6,.25))
 actor=PLAYER.new();actor.position=Vector3(0,.12,3);stage.add_child(actor);actor.setup(RIG.new());sk=actor.rig.skeleton
 await tick_route("settle",30,Vector2.ZERO,false)
 await tick_route("sprint-wall",175,Vector2.UP,true)
 await tick_route("wall-release",45,Vector2.ZERO,false)
 actor.clear_controls();actor.reset_to(Vector3(12,.12,3))
 await tick_route("settle2",30,Vector2.ZERO,false)
 await tick_route("sprint",75,Vector2.UP,true)
 await tick_route("sprint-walk",60,Vector2(0,-.28),false)
 await tick_route("walk-stop",45,Vector2.ZERO,false)
 await tick_route("walk-start",45,Vector2(0,-.28),false)
 await tick_route("walk-sprint",60,Vector2.UP,true)
 await tick_route("stop",45,Vector2.ZERO,false)
 await tick_route("turn",60,Vector2.RIGHT,true)
 out.close();print("RC12 GAIT WITNESS frames=",frame_idx);quit()
